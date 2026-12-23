# fit the shell model on the 1958 US Army firing data and save it to ap_model.json (for python and godot)
# run with: python -m armoursim.calibrate   (needs numpy)
import csv
import json
import math
from pathlib import Path

import numpy as np

from .features import feature_names, limit_features, shatter_features, shatter_names, shell_types

root = Path(__file__).resolve().parents[2]
data_path = root / "ml/data/processed/ballistic_limits.csv"
model_path = root / "shared/ap_model.json"
# godot can only read files inside its own folder, so it needs a copy
godot_path = root / "game/data/ap_model.json"

# diameter (mm) and mass (kg) of each shell, for HVAP (M93, M304) it is the core
# M79, T33, M93 and M304 are from published sources, the others are approximate
# (if one is a bit wrong, the offset of that shell fixes it)
shell_sizes = {
    "M79": (76.2, 6.80), "M339": (76.2, 6.6), "T33": (90.0, 10.91), "T54E1": (90.0, 10.9),
    "M86": (57.0, 3.30), "M61": (75.0, 6.79), "M62": (76.2, 7.00), "M82": (90.0, 10.94),
    "T50E1": (90.0, 10.9), "M93": (38.1, 1.79), "M304": (47.8, 3.63),
}
# how broken the shell was: I = intact, B = broken, S = shattered
breakup_values = {"I": 0.0, "IB": 0.25, "B": 0.5, "IS": 0.5, "BS": 0.75, "S": 1.0}

def load_data(path=data_path):
    with open(path) as f:
        rows = list(csv.DictReader(f))
    # use the average when the report doesn't say how broken the shell was
    known = [breakup_values[r["breakup"]] for r in rows if r["breakup"]]
    avg_broken = sum(known) / len(known)
    for r in rows:
        diameter, mass = shell_sizes[r["shot"]]
        # inches to mm and feet to metres
        r["td"] = float(r["t_in"]) * 25.4 / diameter
        r["v"] = float(r["v50_fps"]) * 0.3048
        r["obl"] = float(r["obl_deg"])
        r["hb"] = float(r["bhn"])
        r["broken"] = breakup_values[r["breakup"]] if r["breakup"] else avg_broken
        # some rows are 3 results from the same shots, so they count for less
        r["weight"] = 1 / int(r["split"])
        r["target"] = math.log(r["v"] * math.sqrt(mass / (diameter / 1000) ** 3))
    return rows

def make_X(rows):
    return np.array([limit_features(r["type"], r["td"], r["obl"], r["hb"], r["armour"] == "cast", r["broken"])
                     for r in rows])

# bayesian linear regression: start with a prior guess and update it with the data
# returns the mean and covariance of the coefficients, the shell offsets and the noise
def fit_limits(rows, n_iter=50):
    y = np.array([r["target"] for r in rows])
    weights = np.array([r["weight"] for r in rows])
    # one extra 0/1 column for each shell, this gives the shell offsets
    shells = sorted(set(r["shot"] for r in rows))
    shell_columns = np.array([[1.0 if r["shot"] == s else 0.0 for s in shells] for r in rows])
    X = np.hstack([make_X(rows), shell_columns])

    # prior guess and how sure we are about it (small sd = more sure)
    # the ln_td guesses are the values the Army found in the same report
    prior_mean = np.zeros(X.shape[1])
    prior_sd = np.ones(X.shape[1])
    prior_sd[len(feature_names):] = 0.05
    for t, exponent in [("AP", 0.85), ("APC", 0.78), ("HVAP", 0.65)]:
        i = feature_names.index(f"{t}.const")
        prior_mean[i], prior_sd[i] = 9.0, 3.0
        i = feature_names.index(f"{t}.ln_td")
        prior_mean[i], prior_sd[i] = exponent, 0.2
    prior = np.diag(1 / prior_sd**2)

    # fit, then trust the rows with big errors less and fit again
    trust = np.ones(len(y))
    noise = 0.1
    for i in range(n_iter):
        w = weights * trust / noise**2
        cov = np.linalg.inv(X.T @ (X * w[:, None]) + prior)
        mean = cov @ (X.T @ (w * y) + prior @ prior_mean)
        error2 = weights * (y - X @ mean) ** 2
        trust = 5 / (4 + error2 / noise**2)
        noise = math.sqrt((trust * error2).sum() / len(y))
    offsets = dict(zip(shells, mean[len(feature_names):]))
    return mean, cov, offsets, noise

# logistic regression for the chance of shattering
def fit_shatter(rows, n_iter=50):
    # only the rows where the report says how broken the shell was
    rows = [r for r in rows if r["breakup"]]
    X = np.array([shatter_features(r["type"], r["v"], r["td"], r["obl"], r["hb"]) for r in rows])
    y = np.array([r["broken"] for r in rows])
    weights = np.array([r["weight"] for r in rows])
    # the prior keeps the coefficients from getting too big
    prior = np.diag(1 / np.array([5.0, 1, 3, 2, 2, 2, 2]) ** 2)
    coef = np.zeros(X.shape[1])
    for i in range(n_iter):
        p = 1 / (1 + np.exp(-X @ coef))
        hessian = X.T @ (X * (weights * p * (1 - p))[:, None]) + prior
        coef = coef + np.linalg.solve(hessian, X.T @ (weights * (y - p)) - prior @ coef)
    return coef

# spread between shots with the same setup, from the standard errors in the report
def get_round_sd(rows):
    values = []
    for r in rows:
        if r["se_fps"] and r["rounds"] and r["split"] == "1":
            values.append(float(r["se_fps"]) * math.sqrt(int(r["rounds"])) / 1.253 / float(r["v50_fps"]))
    return float(np.median(values))

# implement 5 fold cross validation
# note: rows from the same test stay in the same fold, or the test set would be too easy
def cross_val_errors(rows, n_splits=5):
    tests = [(r["shot"], r["armour"], r["obl"], r["t_in"]) for r in rows]
    unique_tests = sorted(set(tests))
    order = np.random.default_rng(0).permutation(len(unique_tests))
    folds = {unique_tests[j]: i % n_splits for i, j in enumerate(order)}
    errors = []
    for i in range(n_splits):
        # create train and test sets for this fold
        train = [r for r, t in zip(rows, tests) if folds[t] != i]
        test = [r for r, t in zip(rows, tests) if folds[t] == i]
        mean, cov, offsets, noise = fit_limits(train)
        predictions = make_X(test) @ mean[:len(feature_names)]
        for r, pred in zip(test, predictions):
            errors.append(pred + offsets.get(r["shot"], 0.0) - r["target"])
        print(f"fold: {i}, train: {len(train)}, test: {len(test)}")
    return np.array(errors)

def main():
    rows = load_data()
    print("rows:", len(rows))
    errors = cross_val_errors(rows)
    abs_errors = np.abs(errors)
    print(f"cross validation error: median {np.median(abs_errors):.1%}, "
          f"90% of rows below {np.quantile(abs_errors, 0.9):.1%}, bias {errors.mean():+.1%}")

    # fit again on all rows
    mean, cov, offsets, noise = fit_limits(rows)
    shatter = fit_shatter(rows)
    n = len(feature_names)
    # 100 random versions of the coefficients, they show how unsure the fit is
    draws = np.random.default_rng(1).multivariate_normal(mean, cov, size=100)
    print(f"noise: {noise:.3f}")
    for name, value, sd in zip(feature_names, mean, np.sqrt(np.diag(cov))):
        print(f"{name}: {value:.3f} +- {sd:.3f}")
    for name, value in zip(shatter_names, shatter):
        print(f"shatter {name}: {value:.3f}")

    shells = {}
    for r in rows:
        diameter, mass = shell_sizes[r["shot"]]
        shells[r["shot"]] = {"type": r["type"], "diameter_mm": diameter, "mass_kg": mass,
                             "offset": round(float(offsets[r["shot"]]), 5)}
    # smallest and biggest t/d that was tested for each type
    td_range = {}
    for t in shell_types:
        td = [r["td"] for r in rows if r["type"] == t]
        td_range[t] = [round(min(td), 2), round(max(td), 2)]

    results = {
        "source": "Bell & Hulbert (1958), DTIC AD0301343, table 3",
        "names": feature_names,
        "mean": mean[:n].round(5).tolist(),
        "sd": np.sqrt(np.diag(cov))[:n].round(5).tolist(),
        "draws": draws[:, :n].round(5).tolist(),
        "shells": shells,
        "round_sd": round(get_round_sd(rows), 4),
        "shatter_names": shatter_names,
        "shatter": shatter.round(5).tolist(),
        "cv_median_abs_error": round(float(np.median(abs_errors)), 4),
        "range": {"obliquity": [0, 70], "bhn": [200, 400], "td": td_range},
    }
    for path in [model_path, godot_path]:
        with open(path, "w") as f:
            json.dump(results, f, indent=1)
            f.write("\n")
        print("saved to", path)

if __name__ == "__main__":
    main()

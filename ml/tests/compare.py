# compares saved numbers with new ones

# the numbers in the files are rounded, and another computer can round the last digit the other way
def almost_same(a, b):
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(almost_same(a[key], b[key]) for key in a)
    if isinstance(a, (list, tuple)) and isinstance(b, (list, tuple)):
        return len(a) == len(b) and all(almost_same(x, y) for x, y in zip(a, b))
    if isinstance(a, float) or isinstance(b, float):
        # up to 1 there are 4 digits after the point, above it only 1
        return abs(a - b) <= (0.002 if abs(a) <= 1 else 0.11)
    return a == b

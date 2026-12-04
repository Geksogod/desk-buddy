"""The character's proportions: joints and the soft shapes that make the body.

Model coordinates: x to the character's left, y up (feet on zero), z towards the face.
The character is about 2.3 units tall.
"""

from .sdf import Body, Cone, Ellipsoid

BONES = ["torso", "head", "tuftLow", "tuftHigh", "earLeft", "earRight", "armLeft", "armRight", "legLeft", "legRight"]

# Where each bone turns.
PIVOTS = {
    "torso": (0.0, 0.30, 0.0),
    "head": (0.0, 0.74, 0.0),
    "tuftLow": (0.0, 1.76, 0.0),
    "tuftHigh": (0.10, 2.10, 0.0),
    "earLeft": (0.60, 1.28, -0.10),
    "earRight": (-0.60, 1.28, -0.10),
    "armLeft": (0.30, 0.56, 0.03),
    "armRight": (-0.30, 0.56, 0.03),
    "legLeft": (0.16, 0.28, 0.02),
    "legRight": (-0.16, 0.28, 0.02),
}

PARENTS = {
    "head": "torso",
    "tuftLow": "head",
    "tuftHigh": "tuftLow",
    "earLeft": "head",
    "earRight": "head",
    "armLeft": "torso",
    "armRight": "torso",
}

# Face parts, on the front of the head.
EYE_X, EYE_Y = 0.31, 1.17
BROW_Y = 1.41
MOUTH_Y = 1.03
CHEEK_X, CHEEK_Y = 0.50, 1.01
SCARF_Y = 0.69
HAND = (0.67, 0.19, 0.11)


def body(ears=True, tuft="curl"):
    """The soft shapes of the body. Without ears for the forest fairy, who flies on real wings instead, and for Bellplume.
    The tuft is a lock curling to the left ("curl"), or left out (None) for Bellplume, who wears chime plumes there."""
    shapes = [
        Ellipsoid("head", (0, 1.25, 0), (0.70, 0.59, 0.63)),
        Ellipsoid("torso", (0, 0.47, 0), (0.33, 0.36, 0.29), blend=0.07),
    ]
    # The tuft: a thick lock that narrows and curls to the character's left.
    style = tuft
    tuft = [((0.00, 1.77, 0), 0.19), ((0.02, 1.93, 0), 0.16), ((0.09, 2.07, 0), 0.12),
            ((0.20, 2.165, 0), 0.082), ((0.31, 2.20, 0), 0.05), ((0.39, 2.18, 0), 0.028)]
    if style is None:
        # No tuft: Bellplume's chime plumes sit there instead.
        tuft = []
    for index in range(len(tuft) - 1):
        (a, ra), (b, rb) = tuft[index], tuft[index + 1]
        bone = "tuftLow" if index < 2 else "tuftHigh"
        shapes.append(Cone(bone, a, b, ra, rb, blend=0.055 if index == 0 else 0.05, tint=min(1.0, index * 0.3)))

    for side, name in ((1, "Left"), (-1, "Right")):
        # Cheeks widen the lower half of the head.
        shapes.append(Ellipsoid("head", (0.29 * side, 1.10, 0.08), (0.43, 0.37, 0.46), blend=0.14))
        # Ears: small flat wings swept back and a little down.
        ear = [] if not ears else [((0.58 * side, 1.31, -0.08), 0.17), ((0.78 * side, 1.27, -0.24), 0.12),
               ((0.90 * side, 1.19, -0.38), 0.07), ((0.95 * side, 1.10, -0.46), 0.03)]
        for index in range(len(ear) - 1):
            (a, ra), (b, rb) = ear[index], ear[index + 1]
            shapes.append(Cone("ear" + name, a, b, ra, rb, blend=0.08 if index == 0 else 0.05,
                               tint=0.35 + 0.3 * index, flat=(1.0, 0.72, 1.0)))
        # Arms point down and out; long enough to show beside the head when raised.
        shapes.append(Cone("arm" + name, (0.30 * side, 0.56, 0.03), (0.50 * side, 0.37, 0.07), 0.125, 0.115, blend=0.06))
        shapes.append(Cone("arm" + name, (0.50 * side, 0.37, 0.07), (0.67 * side, 0.19, 0.11), 0.115, 0.112, blend=0.05))
        shapes.append(Cone("leg" + name, (0.16 * side, 0.30, 0.02), (0.165 * side, 0.13, 0.03), 0.155, 0.15, blend=0.06))
        shapes.append(Ellipsoid("leg" + name, (0.17 * side, 0.082, 0.10), (0.165, 0.095, 0.21), blend=0.06))
    return Body(shapes, BONES)

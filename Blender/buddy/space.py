"""Model space to Blender space. The model has y up and z towards the face; Blender has z up and -y towards the viewer."""

import math

from mathutils import Matrix, Vector

# Rows of the axis change: Blender (x, y, z) = model (x, -z, y).
AXES = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))


def point(p):
    return Vector((float(p[0]), -float(p[2]), float(p[1])))


def rotation(pitch=0.0, yaw=0.0, roll=0.0):
    """A turn given in model axes (pitch about x: nod forward; yaw about y: turn left; roll about z), as a Blender matrix."""
    model = Matrix.Rotation(yaw, 3, "Y") @ Matrix.Rotation(pitch, 3, "X") @ Matrix.Rotation(roll, 3, "Z")
    return AXES @ model @ AXES.transposed()


def scale(x=1.0, y=1.0, z=1.0):
    """A stretch given along the model axes, as a Blender matrix."""
    return Matrix.Diagonal((x, z, y))


def aim(location, target):
    """Euler angles that point an object's -z axis (camera, light) from `location` at `target`."""
    return (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()


def radians(degrees):
    return degrees * math.pi / 180.0

"""Shape helpers the outfits are built with, in model space (x to the character's left, y up, z towards the face)."""

import math

import bmesh
import bpy
import numpy as np

from . import space


def normal(v):
    v = np.asarray(v, dtype=np.float64)
    return v / np.linalg.norm(v)


class OutfitShapes:
    """Meshes, tubes and ellipsoids from model-space points. Subclasses set `collection`."""


    def _mesh(self, name, vertices, faces, material, smooth=True, merge=False):
        """A mesh from model-space vertices."""
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([space.point(v) for v in vertices], [], faces)
        if merge:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bm.to_mesh(mesh)
            bm.free()
        if smooth:
            mesh.shade_smooth()
        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        return obj

    def _grid(self, rows, columns, point):
        """Vertices and quads of a (rows+1) by (columns+1) grid, `point(i, j)` giving each vertex."""
        vertices = [point(i, j) for i in range(rows + 1) for j in range(columns + 1)]
        faces = []
        for i in range(rows):
            for j in range(columns):
                a = i * (columns + 1) + j
                faces.append((a, a + 1, a + columns + 2, a + columns + 1))
        return vertices, faces

    def _ellipsoid(self, name, centre, radii, material, axes=None, shape=None, segments=32, rings=16):
        """A UV ellipsoid in model space. `axes` turns it (columns: its own x, y, z); `shape` may bend each unit point."""
        axes = np.eye(3) if axes is None else np.asarray(axes, dtype=np.float64)

        def point(i, j):
            theta = math.pi * i / rings
            phi = 2 * math.pi * j / segments
            unit = np.array([math.sin(theta) * math.cos(phi), math.cos(theta), math.sin(theta) * math.sin(phi)])
            if shape is not None:
                unit = shape(unit)
            return np.asarray(centre) + axes @ (unit * np.asarray(radii))

        vertices, faces = self._grid(rings, segments, point)
        # Merging the doubled points closes the seam and the poles.
        return self._mesh(name, vertices, faces, material, merge=True)

    def _tube(self, name, points, thickness, material):
        """A round tube through model-space points."""
        data = bpy.data.curves.new(name, "CURVE")
        data.dimensions = "3D"
        data.bevel_depth = thickness / 2
        data.bevel_resolution = 4
        data.use_fill_caps = True
        spline = data.splines.new("NURBS")
        spline.points.add(len(points) - 1)
        for spline_point, p in zip(spline.points, points):
            b = space.point(p)
            spline_point.co = (b.x, b.y, b.z, 1)
        spline.use_endpoint_u = True
        spline.order_u = min(4, len(points))
        data.resolution_u = 10
        obj = bpy.data.objects.new(name, data)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        return obj

    def _tilt_z(self, angle):
        c, s = math.cos(angle), math.sin(angle)
        return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])

    def _join(self, name, objects):
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        bpy.ops.object.join()
        joined = bpy.context.active_object
        joined.name = name
        return joined


    def _box(self, name, centre, axes, half, material, bevel=0.03):
        """A rounded box: `axes` (columns) turn it, `half` gives its half sizes along them."""
        axes = np.asarray(axes, dtype=np.float64)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=2.0)
        for vertex in bm.verts:
            vertex.co = space.point(np.asarray(centre) + axes @ (np.array(vertex.co) * np.asarray(half)))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        round_ = obj.modifiers.new("round", "BEVEL")
        round_.width = bevel
        round_.segments = 6
        if hasattr(round_, "harden_normals"):
            round_.harden_normals = True
        mesh.shade_smooth()
        return obj

    def _loop(self, name, points, thickness, material):
        """A round tube through model-space points, closed back to the first."""
        data = bpy.data.curves.new(name, "CURVE")
        data.dimensions = "3D"
        data.bevel_depth = thickness / 2
        data.bevel_resolution = 4
        spline = data.splines.new("POLY")
        spline.points.add(len(points) - 1)
        for spline_point, p in zip(spline.points, points):
            b = space.point(p)
            spline_point.co = (b.x, b.y, b.z, 1)
        spline.use_cyclic_u = True
        obj = bpy.data.objects.new(name, data)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        return obj

    def _sweep(self, name, points, radius, material, depth=1.0, grooves=0.0, lobes=6, samples=72, ring=28, facing=None):
        """A soft tube along a smooth curve through `points`: `radius(t)` (t 0...1 along it) sets its width, `depth`
        squeezes it front to back, `grooves` cuts `lobes` shallow channels along it, like locks of hair. `facing(point)`
        says which way is "front" there (towards the viewer by default), e.g. out of the head for a lock lying on it.
        Capped at the root; a radius of 0 at the end makes a point."""
        points = [np.asarray(p, dtype=np.float64) for p in points]
        # Catmull-Rom through the points, the ends doubled.
        padded = [points[0]] + points + [points[-1]]
        curve = []
        for index in range(samples + 1):
            u = index / samples * (len(points) - 1)
            k = min(int(u), len(points) - 2)
            f = u - k
            p0, p1, p2, p3 = padded[k], padded[k + 1], padded[k + 2], padded[k + 3]
            curve.append(0.5 * (2 * p1 + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                                + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f))
        vertices, faces = [], []
        for index, centre in enumerate(curve):
            t = index / samples
            ahead = curve[min(index + 1, samples)] - curve[max(index - 1, 0)]
            tangent = normal(ahead)
            side = normal(np.cross(tangent, facing(centre) if facing else [0, 0, 1.0]))
            front = np.cross(side, tangent)
            r = radius(t)
            for j in range(ring):
                a = 2 * math.pi * j / ring
                cut = 1 - grooves * (0.5 - 0.5 * math.cos(lobes * a)) ** 2
                vertices.append(centre + (side * math.cos(a) + front * depth * math.sin(a)) * r * cut)
        for index in range(samples):
            for j in range(ring):
                a, b = index * ring + j, index * ring + (j + 1) % ring
                faces.append((a, b, b + ring, a + ring))
        vertices.append(curve[0])
        root = len(vertices) - 1
        for j in range(ring):
            faces.append((root, (j + 1) % ring, j))
        return self._mesh(name, vertices, faces, material, merge=True)

    def _flat(self, name, outlines, material, thickness=0.06, bevel=0.012):
        """A flat piece lying in the x-z plane (facing up, +y), from outlines of (x, z) points joined into one
        object: what the effects stand up to face the camera."""
        bm = bmesh.new()
        for outline in outlines:
            ring = [bm.verts.new(space.point((x, 0.0, z))) for x, z in outline]
            face = bm.faces.new(ring)
            extruded = bmesh.ops.extrude_face_region(bm, geom=[face])
            bmesh.ops.translate(bm, verts=[e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)],
                                vec=space.point((0, thickness, 0)))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for vertex in mesh.vertices:
            vertex.co.z -= thickness / 2
        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        round_ = obj.modifiers.new("round", "BEVEL")
        round_.width = bevel
        round_.segments = 3
        mesh.shade_smooth()
        return obj

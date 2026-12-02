"""Soft-shape modelling: the body is a set of simple shapes melted together, turned into one smooth mesh.

Each shape is a signed distance function (negative inside). Shapes are joined with a smooth union, so
every join gets a soft fillet instead of a crease. The surface is meshed with surface nets: one vertex
per grid cell the surface passes through. A vertex follows the bones whose shapes are nearest, so the
joints bend without seams.

Coordinates here are model coordinates: x to the character's left, y up, z towards the face.
"""

import numpy as np


class Shape:
    """One soft shape. `blend` is the width of the fillet where it meets the shapes before it."""

    def __init__(self, bone, blend=0.08, tint=0.0):
        self.bone = bone
        self.blend = blend
        self.tint = tint

    def distance(self, points):
        raise NotImplementedError


class Ellipsoid(Shape):
    def __init__(self, bone, center, radii, blend=0.08, tint=0.0):
        super().__init__(bone, blend, tint)
        self.center = np.asarray(center, dtype=np.float32)
        self.radii = np.asarray(radii, dtype=np.float32)

    def distance(self, points):
        q = points - self.center
        k0 = np.linalg.norm(q / self.radii, axis=1)
        k1 = np.linalg.norm(q / (self.radii * self.radii), axis=1)
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)


class Cone(Shape):
    """A rounded cone from `start` to `end` with a radius at each end. `flat` squeezes it along the axes."""

    def __init__(self, bone, start, end, start_radius, end_radius, blend=0.08, tint=0.0, flat=(1.0, 1.0, 1.0)):
        super().__init__(bone, blend, tint)
        self.flat = np.asarray(flat, dtype=np.float32)
        self.start = np.asarray(start, dtype=np.float32) / self.flat
        self.end = np.asarray(end, dtype=np.float32) / self.flat
        self.start_radius = start_radius
        self.end_radius = end_radius

    def distance(self, points):
        p = points / self.flat - self.start
        axis = self.end - self.start
        h = np.clip(p @ axis / float(axis @ axis), 0.0, 1.0)
        radius = self.start_radius + (self.end_radius - self.start_radius) * h
        distance = np.linalg.norm(p - np.outer(h, axis), axis=1) - radius
        return distance * float(self.flat.min())


class Body:
    """A list of shapes with one combined surface."""

    def __init__(self, shapes, bone_names):
        self.shapes = shapes
        self.bone_names = bone_names

    def distance(self, points):
        total = None
        for shape in self.shapes:
            d = shape.distance(points)
            if total is None:
                total = d
                continue
            k = shape.blend
            h = np.maximum(k - np.abs(total - d), 0.0) / k
            total = np.minimum(total, d) - h * h * k * 0.25
        return total

    def bounds(self, margin):
        low = np.full(3, np.inf, dtype=np.float32)
        high = np.full(3, -np.inf, dtype=np.float32)
        for shape in self.shapes:
            if isinstance(shape, Ellipsoid):
                low = np.minimum(low, shape.center - shape.radii)
                high = np.maximum(high, shape.center + shape.radii)
            else:
                reach = max(shape.start_radius, shape.end_radius)
                for point in (shape.start * shape.flat, shape.end * shape.flat):
                    low = np.minimum(low, point - reach)
                    high = np.maximum(high, point + reach)
        return low - margin, high + margin

    def surface_point(self, x, y):
        """The point on the front of the body (the +z side) at the given x and y."""
        near, far = 2.0, -2.0
        zs = np.linspace(near, far, 400, dtype=np.float32)
        points = np.stack([np.full_like(zs, x), np.full_like(zs, y), zs], axis=1)
        inside = np.nonzero(self.distance(points) < 0)[0]
        if len(inside) == 0:
            return None
        outer, inner = zs[inside[0] - 1], zs[inside[0]]
        for _ in range(20):
            middle = (outer + inner) / 2
            if self.distance(np.array([[x, y, middle]], dtype=np.float32))[0] < 0:
                inner = middle
            else:
                outer = middle
        return np.array([x, y, (outer + inner) / 2], dtype=np.float32)

    def mesh(self, cell):
        """Returns vertices (N, 3), quads (M, 4), bone weights (N, bones) and tint (N,)."""
        low, high = self.bounds(cell * 3)
        counts = np.ceil((high - low) / cell).astype(int)
        nx, ny, nz = counts
        axes = [low[i] + cell * np.arange(counts[i] + 1, dtype=np.float32) for i in range(3)]
        grid = np.stack(np.meshgrid(*axes, indexing="ij"), axis=-1)
        values = np.empty((nx + 1) * (ny + 1) * (nz + 1), dtype=np.float32)
        flat = grid.reshape(-1, 3)
        # In slices, to keep the temporary arrays small.
        for start in range(0, len(flat), 400_000):
            values[start:start + 400_000] = self.distance(flat[start:start + 400_000])
        values = values.reshape(nx + 1, ny + 1, nz + 1)
        inside = values < 0

        corners = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
        count = np.zeros((nx, ny, nz), dtype=np.int8)
        for dx, dy, dz in corners:
            count += inside[dx:dx + nx, dy:dy + ny, dz:dz + nz]
        mixed = (count > 0) & (count < 8)
        cells = np.argwhere(mixed)
        cell_index = np.full((nx, ny, nz), -1, dtype=np.int64)
        cell_index[mixed] = np.arange(len(cells))

        # One vertex per mixed cell: the average of the points where the surface crosses its edges.
        edges = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        total = np.zeros((len(cells), 3), dtype=np.float32)
        crossings = np.zeros(len(cells), dtype=np.float32)
        i, j, k = cells[:, 0], cells[:, 1], cells[:, 2]
        for a, b in edges:
            ax, ay, az = corners[a]
            bx, by, bz = corners[b]
            va = values[i + ax, j + ay, k + az]
            vb = values[i + bx, j + by, k + bz]
            crossing = (va < 0) != (vb < 0)
            t = np.where(crossing, va / np.where(crossing, va - vb, 1.0), 0.0)
            pa = grid[i + ax, j + ay, k + az]
            pb = grid[i + bx, j + by, k + bz]
            total += np.where(crossing[:, None], pa + (pb - pa) * t[:, None], 0.0)
            crossings += crossing
        vertices = total / crossings[:, None]

        # Every grid edge the surface crosses is shared by four cells: their vertices make one quad.
        quads = []
        ex = np.argwhere(inside[:-1, 1:ny, 1:nz] != inside[1:, 1:ny, 1:nz]) + (0, 1, 1)
        quads.append(self._quads(cell_index, inside, ex, [(0, -1, -1), (0, 0, -1), (0, 0, 0), (0, -1, 0)], False))
        ey = np.argwhere(inside[1:nx, :-1, 1:nz] != inside[1:nx, 1:, 1:nz]) + (1, 0, 1)
        quads.append(self._quads(cell_index, inside, ey, [(-1, 0, -1), (0, 0, -1), (0, 0, 0), (-1, 0, 0)], True))
        ez = np.argwhere(inside[1:nx, 1:ny, :-1] != inside[1:nx, 1:ny, 1:]) + (1, 1, 0)
        quads.append(self._quads(cell_index, inside, ez, [(-1, -1, 0), (0, -1, 0), (0, 0, 0), (-1, 0, 0)], False))
        quads = np.concatenate(quads)

        weights, tint = self.weights(vertices)
        return vertices, quads, weights, tint

    @staticmethod
    def _quads(cell_index, inside, edges, ring, flip_when_inside):
        i, j, k = edges[:, 0], edges[:, 1], edges[:, 2]
        quad = np.stack([cell_index[i + dx, j + dy, k + dz] for dx, dy, dz in ring], axis=1)
        # The ring is ordered so the face points along the edge; flip it when the solid is on that side.
        flip = inside[i, j, k] == flip_when_inside
        quad[flip] = quad[flip][:, ::-1]
        return quad

    def weights(self, vertices, falloff=0.05):
        """How much each vertex follows each bone, and how much of the cool tip colour it gets."""
        weights = np.zeros((len(vertices), len(self.bone_names)), dtype=np.float32)
        tint = np.zeros(len(vertices), dtype=np.float32)
        total = np.zeros(len(vertices), dtype=np.float32)
        for shape in self.shapes:
            influence = np.exp(-np.maximum(shape.distance(vertices), 0.0) / falloff)
            weights[:, self.bone_names.index(shape.bone)] += influence
            tint += influence * shape.tint
            total += influence
        return weights / np.maximum(total, 1e-6)[:, None], tint / np.maximum(total, 1e-6)

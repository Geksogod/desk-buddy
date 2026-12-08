import AppKit
import SceneKit
import simd

/// The things the buddy works with on its projects and carries home, in its own scene: the easel with the painting
/// growing on it, a brush and a palette in its hands, the tower of blocks beside it, the book, and a find in its hand.
@MainActor
final class BuddyProjectProps {
    private let _figure: BuddyFigure
    private let _painter: BuddyCanvasPainter
    /// Where the easel stands, beside the buddy on its right (screen left), a little back, turned towards it and the
    /// viewer: the brush in its outstretched hand meets the right part of the canvas from the front.
    private let _easelPlace = SIMD3<Float>(-1.33, 0, -0.22)
    private let _easelTurn: Float = 0.55
    /// The canvas board on the easel (Blender/buddy/life.py: CANVAS_CENTRE, CANVAS_HALF, CANVAS_LEAN).
    private let _canvasCentre = SIMD3<Float>(0, 1.02, 0.04)
    private let _canvasHalf = SIMD2<Float>(0.38, 0.3)
    private let _canvasLean: Float = -0.12
    /// The tower's place, and the size of a block.
    private let _towerPlace = SIMD3<Float>(-1.02, 0, 0.12)
    private let _block: Float = 0.3
    private let _blockCount = 6

    private let _easel: SCNNode
    private let _canvasMaterial = SCNMaterial()
    private var _canvas: BuddyCanvas?
    private let _brush: SCNNode
    private let _palette: SCNNode
    private let _book: SCNNode
    private var _blocks: [SCNNode] = []
    private var _blockTurns: [Float] = []
    private var _fall: [(position: SIMD3<Float>, velocity: SIMD3<Float>, spin: SIMD3<Float>, turn: simd_quatf)] = []
    private var _towerPutAway = false
    private var _finds: [String: SCNNode] = [:]
    private var _shownFind: SCNNode?
    /// Each outfit's backpack and its lid; and where it is set down, beside the buddy (screen left), turned to it.
    private var _backpacks: [String: (bag: SCNNode, lid: SCNNode)] = [:]
    /// Right under the hand reaching out to the side, so what it holds goes in through the opening.
    private let _backpackPlace = SIMD3<Float>(-0.86, 0, 0.08)
    private let _backpackTurn: Float = 0.3
    /// The lid's hinge along the top of the backpack's back (Blender/buddy/life.py: BACKPACK_HINGE).
    private let _backpackHinge = SIMD3<Float>(0, 0.56, -0.15)

    init(figure: BuddyFigure, painter: BuddyCanvasPainter) {
        _figure = figure
        _painter = painter
        _easel = figure.makeProp("easel")
        _easel.simdPosition = _easelPlace
        _easel.simdOrientation = simd_quatf(angle: _easelTurn, axis: SIMD3(0, 1, 0))
        let plane = SCNPlane(width: CGFloat(_canvasHalf.x * 2 - 0.04), height: CGFloat(_canvasHalf.y * 2 - 0.04))
        _canvasMaterial.lightingModel = .constant
        _canvasMaterial.isDoubleSided = false
        _canvasMaterial.diffuse.contents = NSColor(srgbRed: 0.98, green: 0.96, blue: 0.9, alpha: 1)
        _canvasMaterial.diffuse.mipFilter = .linear
        plane.materials = [_canvasMaterial]
        let canvas = SCNNode(geometry: plane)
        let lean = simd_quatf(angle: _canvasLean, axis: SIMD3(1, 0, 0))
        canvas.simdPosition = _canvasCentre + lean.act(SIMD3(0, 0, 0.0215))
        canvas.simdOrientation = lean
        _easel.addChildNode(canvas)
        _brush = figure.makeProp("brush")
        _palette = figure.makeProp("palette")
        _book = figure.makeProp("book")
        figure.node.addChildNode(_easel)
        figure.anchors["handRight"]?.addChildNode(_brush)
        figure.anchors["handLeft"]?.addChildNode(_palette)
        figure.node.addChildNode(_book)
        for index in 0..<_blockCount {
            let block = figure.makeProp("block.\(index % 4)")
            figure.node.addChildNode(block)
            _blocks.append(block)
            _blockTurns.append(Float(index % 3 - 1) * 0.12 + Float(index) * 0.05)
        }
        for node in [_easel, _brush, _palette, _book] + _blocks { node.isHidden = true }
    }

    /// A new painting on the easel: blank until painted.
    func startPainting(_ plan: BuddyPaintingPlan) {
        _canvas = BuddyCanvas(plan: plan, painter: _painter, size: CGSize(width: 380, height: 300))
        if let blank = _canvas?.paint(to: 0) { _canvasMaterial.diffuse.contents = blank }
    }

    /// The easel shown by `shown` (0 gone, 1 there), its picture painted up to `progress`.
    func setEasel(shown: Float, progress: Double) {
        if shown <= 0.002, _easel.isHidden { return }
        show(_easel, shown)
        guard shown > 0.002, let canvas = _canvas, let picture = canvas.paint(to: progress) else { return }
        _canvasMaterial.diffuse.contents = picture
    }

    /// The brush in the right hand and the palette in the left, upright whatever the arms do.
    func setTools(brush: Float, palette: Float) {
        if brush <= 0.002, palette <= 0.002, _brush.isHidden, _palette.isHidden { return }
        show(_brush, brush)
        show(_palette, palette)
        let body = _figure.ground.simdWorldOrientation
        if brush > 0.002 {
            // Bristles to the easel, a little up.
            _brush.simdPosition = SIMD3(0, 0, 0.04)
            _brush.simdWorldOrientation = body * simd_quatf(angle: 0.95, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: -0.35, axis: SIMD3(1, 0, 0))
        }
        if palette > 0.002 {
            _palette.simdPosition = SIMD3(0.05, 0.03, 0.06)
            _palette.simdWorldOrientation = body * simd_quatf(angle: -0.25, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: -0.45, axis: SIMD3(1, 0, 0))
        }
    }

    /// The tower: `blocks` stacked (the newest popping in by `pop`), and once `topple` starts it falls over and the
    /// blocks tumble away.
    func setTower(shown: Float, blocks: Int, pop: Float, carried: Float, topple: Float, dt: Float) {
        let isAway = shown <= 0.002 && topple <= 0.001
        if isAway, _towerPutAway { return }
        _towerPutAway = isAway
        if topple <= 0.001 { _fall.removeAll() }
        for (index, node) in _blocks.enumerated() {
            if index == blocks, carried > 0.002, topple <= 0.001, let hands = handsMiddle() {
                // The next block, in its hands on the way up.
                node.isHidden = false
                node.simdPosition = hands.position + hands.turn.act(SIMD3(0, 0.02, 0.16))
                node.simdOrientation = hands.turn
                node.simdScale = SIMD3(repeating: max(0.001, carried.overshoot * shown))
                continue
            }
            let present = index < blocks
            let size = present ? (index == blocks - 1 ? pop.overshoot : 1) * shown : 0
            node.isHidden = size <= 0.002
            guard !node.isHidden else { continue }
            let rest = _towerPlace + SIMD3(0.03 * sin(Float(index) * 2.1), _block / 2 + Float(index) * _block, 0.02 * cos(Float(index) * 1.7))
            let turn = simd_quatf(angle: _blockTurns[index], axis: SIMD3(0, 1, 0))
            if topple > 0.001 {
                if _fall.count != _blocks.count { startFall() }
                let fade = 1 - ((topple - 0.75) / 0.25).clamped01
                step(index, dt: dt)
                node.simdPosition = _fall[index].position
                node.simdOrientation = _fall[index].turn
                node.simdScale = SIMD3(repeating: max(0.001, size * fade))
            } else {
                node.simdPosition = rest
                node.simdOrientation = turn
                node.simdScale = SIMD3(repeating: max(0.001, size))
            }
        }
    }

    private func startFall() {
        _fall = _blocks.enumerated().map { index, _ in
            let height = Float(index)
            let position = _towerPlace + SIMD3(0, _block / 2 + height * _block, 0)
            // Pushed from the buddy's side: the top goes furthest, out to the left and a little towards the viewer.
            let velocity = SIMD3<Float>(-0.4 - 0.35 * height + Float.random(in: -0.2...0.2), 0.6 + Float.random(in: 0...0.8),
                                        Float.random(in: 0...0.5))
            let spin = SIMD3<Float>(Float.random(in: -3...3), Float.random(in: -2...2), 2 + 1.5 * height)
            return (position, velocity, spin, simd_quatf(angle: _blockTurns[index], axis: SIMD3(0, 1, 0)))
        }
    }

    /// Simple tumbling: gravity, bounces on the ground, a wall at the edge of the picture.
    private func step(_ index: Int, dt: Float) {
        var block = _fall[index]
        block.velocity.y -= 7 * dt
        block.position += block.velocity * dt
        if block.position.y < _block / 2 {
            block.position.y = _block / 2
            block.velocity.y = abs(block.velocity.y) * 0.35
            block.velocity.x *= 0.6
            block.velocity.z *= 0.6
            block.spin *= 0.5
        }
        if block.position.x < -1.6 {
            block.position.x = -1.6
            block.velocity.x = abs(block.velocity.x) * 0.3
        }
        let spin = simd_length(block.spin)
        if spin > 0.001 { block.turn = simd_quatf(angle: spin * dt, axis: block.spin / spin) * block.turn }
        _fall[index] = block
    }

    /// The book, open in both hands, tipped towards its face.
    func setBook(shown: Float) {
        if shown <= 0.002, _book.isHidden { return }
        show(_book, shown)
        guard shown > 0.002, let hands = handsMiddle() else { return }
        // Low and well out in front: its big head stays above and behind the book.
        _book.simdPosition = hands.position + hands.turn.act(SIMD3(0, -0.03, 0.2))
        _book.simdOrientation = hands.turn * simd_quatf(angle: -0.4, axis: SIMD3(1, 0, 0))
    }

    /// Between the hands, in the figure's space, and the way the body faces.
    private func handsMiddle() -> (position: SIMD3<Float>, turn: simd_quatf)? {
        guard let left = _figure.anchors["handLeft"], let right = _figure.anchors["handRight"] else { return nil }
        let space = _figure.node
        let position = (left.simdConvertPosition(.zero, to: space) + right.simdConvertPosition(.zero, to: space)) / 2
        return (position, _figure.ground.simdOrientation)
    }

    /// The find in its right hand (a trinket id), upright, shown by `shown`; nil: none.
    func setFind(_ id: String?, shown: Float) {
        if id == nil, _shownFind == nil { return }
        let node = id.map { find(for: $0) }
        if let shownFind = _shownFind, shownFind !== node { shownFind.isHidden = true }
        _shownFind = node
        guard let node else { return }
        show(node, shown)
        guard shown > 0.002 else { return }
        node.simdPosition = SIMD3(0.0, -0.12, 0.08)
        node.simdWorldOrientation = _figure.ground.simdWorldOrientation * simd_quatf(angle: 0.3, axis: SIMD3(0, 1, 0))
        node.simdScale *= id.flatMap { _findScales[$0] } ?? 1.6
    }

    /// The backpack of the outfit `skin`, set down beside it by `shown` (0 away), its lid opened by `lid` (0 shut).
    func setBackpack(skin: String, shown: Float, lid: Float) {
        for (outfit, pack) in _backpacks where outfit != skin { pack.bag.isHidden = true }
        guard shown > 0.002 || _backpacks[skin] != nil else { return }
        let pack = backpack(for: skin)
        show(pack.bag, shown)
        guard shown > 0.002 else { return }
        pack.lid.simdOrientation = simd_quatf(angle: -1.95 * lid.smoothStep, axis: SIMD3(1, 0, 0))
    }

    private func backpack(for skin: String) -> (bag: SCNNode, lid: SCNNode) {
        if let pack = _backpacks[skin] { return pack }
        let bag = _figure.makeProp("backpack." + skin)
        let lid = _figure.makeProp("backpackLid." + skin)
        lid.simdPosition = _backpackHinge
        bag.addChildNode(lid)
        bag.simdPosition = _backpackPlace
        bag.simdOrientation = simd_quatf(angle: _backpackTurn, axis: SIMD3(0, 1, 0))
        bag.isHidden = true
        _figure.node.addChildNode(bag)
        _backpacks[skin] = (bag, lid)
        return (bag, lid)
    }

    /// Each find's scale in the hand: big enough to see, every one about the same size whatever it is.
    private var _findScales: [String: Float] = [:]
    private let _findSize: Float = 0.42

    private func find(for id: String) -> SCNNode {
        if let node = _finds[id] { return node }
        let node = _figure.makeProp("trinket." + id)
        let (low, high) = node.boundingBox
        let extent = max(Float(high.x - low.x), Float(high.y - low.y), Float(high.z - low.z))
        _findScales[id] = extent > 0.01 ? min(2.2, _findSize / extent) : 1.6
        node.isHidden = true
        _figure.anchors["handRight"]?.addChildNode(node)
        _finds[id] = node
        return node
    }

    private func show(_ node: SCNNode, _ amount: Float) {
        node.isHidden = amount <= 0.002
        node.simdScale = SIMD3(repeating: max(0.001, amount.overshoot))
    }
}

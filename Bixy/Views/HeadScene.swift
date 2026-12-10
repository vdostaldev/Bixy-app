import SceneKit
import UIKit
import simd

/// Builds the 3D bust: one mesh, skinned with three bones (torso, base of the
/// neck, top of the neck). A head rotation is split between the two neck
/// joints, so the neck bends and the head travels forward like a real slouch
/// instead of spinning around its own centre. Shoulders and chest stay still.
///
/// Model: Resources/Models/Bust.mesh plus Buds{White,Dark,Metal}.mesh, made by
/// tools/prepare_model.py (see README for the source). Units: 5 per metre,
/// origin under the skull, Y up, facing +Z. The skin weights are stored in
/// Bust.mesh, so they match the script's preview exactly. The earbuds ride on
/// the head bone.
final class HeadRig {
    static let shared = HeadRig()

    static let background = UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1)

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let neckBone = SCNNode()
    let headBone = SCNNode()
    private let rig = SCNNode()
    private let torsoBone = SCNNode()
    /// The meshes (body, earbuds). Dropped in the background to save memory.
    private var modelNodes: [SCNNode] = []

    /// Joint positions in model units: base of the neck (C7) and top (atlas).
    private static let neckJoint = SIMD3<Float>(0, -0.60, -0.275)
    private static let headJoint = SIMD3<Float>(0, -0.025, 0)
    /// Share of a head rotation taken by the lower neck joint.
    private static let neckShare: Float = 0.6
    /// Near-profile view: the bust is turned toward the left of the screen,
    /// so a forward slouch reads clearly.
    private static let bodyYaw: Float = -1.0

    /// Applies the head pose (relative to the calibrated baseline), split over
    /// the two neck joints. Called on the render thread.
    func apply(headPose q: simd_quatf) {
        let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let lower = simd_slerp(identity, q, Self.neckShare)
        neckBone.simdOrientation = lower
        headBone.simdOrientation = simd_normalize(lower.inverse * q)
    }

    private init() {
        scene.background.contents = HeadRig.background

        rig.name = "rig"
        rig.simdEulerAngles = SIMD3<Float>(0, Self.bodyYaw, 0)
        scene.rootNode.addChildNode(rig)

        torsoBone.name = "torso"
        rig.addChildNode(torsoBone)

        neckBone.name = "neck"
        neckBone.simdPosition = Self.neckJoint
        torsoBone.addChildNode(neckBone)

        headBone.name = "head"
        headBone.simdPosition = Self.headJoint - Self.neckJoint
        neckBone.addChildNode(headBone)

        loadModel()
        setUpCamera()
        setUpLights()
    }

    // MARK: Model loading

    /// Loads the meshes if they are not loaded. Main thread, while no view renders.
    func loadModel() {
        guard modelNodes.isEmpty else { return }
        if let mesh = Self.loadSkinnedMesh(torso: torsoBone, neck: neckBone, head: headBone) {
            rig.addChildNode(mesh)
            modelNodes.append(mesh)
        } else {
            addFallbackHead()
        }
        addEarbuds()
    }

    /// Frees the meshes (tens of MB) while the app is in the background, so
    /// iOS is less likely to end the app mid-session to reclaim memory.
    func unloadModel() {
        modelNodes.forEach { $0.removeFromParentNode() }
        modelNodes.removeAll()
    }

    private static var skinMaterial: SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.86, alpha: 1)
        m.roughness.contents = 0.78
        m.metalness.contents = 0.0
        m.isDoubleSided = true
        return m
    }

    private static func loadSkinnedMesh(torso: SCNNode, neck: SCNNode, head: SCNNode) -> SCNNode? {
        guard let url = Bundle.main.url(forResource: "Bust", withExtension: "mesh"),
              let obj = BinaryMesh.load(url: url) else { return nil }

        let count = obj.vertexCount
        guard obj.weights.count == count * 3 else { return nil }
        let geometry = obj.makeGeometry()
        geometry.materials = [skinMaterial]

        // Weights per vertex: torso, lower neck joint, upper neck joint.
        let weights = obj.weights
        var boneIndices = [UInt16](repeating: 0, count: count * 3)
        for i in 0..<count {
            boneIndices[i * 3] = 0
            boneIndices[i * 3 + 1] = 1
            boneIndices[i * 3 + 2] = 2
        }
        let weightSource = SCNGeometrySource(
            data: Data(bytes: weights, count: weights.count * MemoryLayout<Float>.size),
            semantic: .boneWeights, vectorCount: count, usesFloatComponents: true,
            componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let indexSource = SCNGeometrySource(
            data: Data(bytes: boneIndices, count: boneIndices.count * MemoryLayout<UInt16>.size),
            semantic: .boneIndices, vectorCount: count, usesFloatComponents: false,
            componentsPerVector: 3, bytesPerComponent: 2, dataOffset: 0, dataStride: 6)

        // Inverse bind transforms: from model space into each bone's space.
        func inverseBind(_ p: SIMD3<Float>) -> NSValue {
            NSValue(scnMatrix4: SCNMatrix4MakeTranslation(-p.x, -p.y, -p.z))
        }
        let skinner = SCNSkinner(
            baseGeometry: geometry, bones: [torso, neck, head],
            boneInverseBindTransforms: [inverseBind(.zero), inverseBind(neckJoint), inverseBind(headJoint)],
            boneWeights: weightSource, boneIndices: indexSource)
        skinner.skeleton = torso

        let node = SCNNode(geometry: geometry)
        node.name = "bust"
        node.skinner = skinner
        return node
    }

    private func addEarbuds() {
        let parts: [(String, UIColor, CGFloat)] = [
            ("BudsWhite", UIColor(white: 0.97, alpha: 1), 0.35),
            ("BudsDark", UIColor(white: 0.08, alpha: 1), 0.5),
            ("BudsMetal", UIColor(white: 0.75, alpha: 1), 0.3),
        ]
        for (name, color, roughness) in parts {
            guard let url = Bundle.main.url(forResource: name, withExtension: "mesh"),
                  let mesh = BinaryMesh.load(url: url) else { continue }
            let geometry = mesh.makeGeometry()
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = color
            m.roughness.contents = roughness
            m.metalness.contents = name == "BudsMetal" ? 0.8 : 0.0
            geometry.materials = [m]
            let node = SCNNode(geometry: geometry)
            node.name = name
            node.simdPosition = -Self.headJoint // model coordinates under the head bone
            headBone.addChildNode(node)
            modelNodes.append(node)
        }
    }

    /// Only used if the bundled model is missing.
    private func addFallbackHead() {
        let headGeo = SCNSphere(radius: 0.5)
        headGeo.segmentCount = 48
        headGeo.materials = [Self.skinMaterial]
        let head = SCNNode(geometry: headGeo)
        head.scale = SCNVector3(0.8, 1.1, 0.95)
        head.simdPosition = SIMD3<Float>(0, 0.35, 0.1) - Self.headJoint
        headBone.addChildNode(head)
        modelNodes.append(head)

        let shoulders = SCNNode(geometry: SCNCapsule(capRadius: 0.45, height: 2.6))
        shoulders.geometry?.materials = [Self.skinMaterial]
        shoulders.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
        shoulders.position = SCNVector3(0, -1.0, 0)
        scene.rootNode.addChildNode(shoulders)
        modelNodes.append(shoulders)
    }

    // MARK: Camera and lights

    /// Visible width in model units (head and shoulders, about 39 cm).
    private static let viewWidth: Float = 1.97
    private static let cameraDistance: Float = 14
    /// Slightly below eye level, looking a touch up.
    private static let cameraPitch: Float = 0.04
    /// Middle of the head (top of the skull 0.85, chin -0.35), in model units.
    private static let headMiddle: Float = 0.25
    private var aspect: Float = 393.0 / 852.0
    private var openFraction: Float = 0.62

    private func setUpCamera() {
        let camera = SCNCamera()
        // Fixed width, so the framing is the same on every phone; taller
        // screens show more of the (blurred) chest below.
        camera.projectionDirection = .horizontal
        // Telephoto: far away with a narrow lens, so the face is not bulged by
        // perspective the way a close wide-angle camera would.
        let halfWidth = Self.viewWidth / 2
        camera.fieldOfView = CGFloat(2 * atan(halfWidth / Self.cameraDistance) * 180 / .pi)
        camera.zNear = 8
        camera.zFar = 22
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        placeCamera()
    }

    /// Frames the head in the middle of the open area above the controls.
    /// `aspect` is the view's width / height; `openFraction` is how much of the
    /// view's height, from the top, is not covered by the control panel.
    func frame(aspect: Float, openFraction: Float, animated: Bool = false) {
        guard aspect > 0.1, openFraction > 0.2 else { return }
        guard abs(aspect - self.aspect) > 0.001 || abs(openFraction - self.openFraction) > 0.002 else { return }
        self.aspect = aspect
        self.openFraction = openFraction
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.35 : 0
        placeCamera()
        SCNTransaction.commit()
    }

    private func placeCamera() {
        let visibleHeight = Self.viewWidth / aspect
        // The middle of the head sits at half the open height from the top.
        let centerY = Self.headMiddle - (0.5 - openFraction / 2) * visibleHeight
        // Head slightly right of centre, face toward the open space on the left.
        let centerX: Float = -0.142
        let d = Self.cameraDistance
        cameraNode.simdPosition = SIMD3<Float>(centerX, centerY - d * sin(Self.cameraPitch), d * cos(Self.cameraPitch))
        cameraNode.simdLook(at: SIMD3<Float>(centerX, centerY, 0))
    }

    private func setUpLights() {
        func directional(_ intensity: CGFloat, from position: SCNVector3, white: CGFloat = 1) {
            let light = SCNLight()
            light.type = .directional
            light.intensity = intensity
            light.color = UIColor(white: white, alpha: 1)
            let node = SCNNode()
            node.light = light
            node.position = position
            node.look(at: SCNVector3(0, 0, 0))
            scene.rootNode.addChildNode(node)
        }
        directional(950, from: SCNVector3(-2.0, 2.4, 3.0))   // key
        directional(320, from: SCNVector3(3.0, 0.2, 2.0))    // fill
        directional(650, from: SCNVector3(0.8, 2.2, -3.0))   // rim

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 160
        ambient.color = UIColor(white: 0.9, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)
    }
}

/// Triangle mesh in the binary format written by tools/prepare_model.py:
/// "BST2", UInt32 vertex count, UInt32 index count, UInt32 flags (1 = weights),
/// then Float32 positions, Float32 normals, optional Float32 weights (3 per
/// vertex) and UInt32 indices, all little endian.
struct BinaryMesh {
    var positions: [Float] = []
    var normals: [Float] = []
    var weights: [Float] = []
    var indices: [UInt32] = []

    var vertexCount: Int { positions.count / 3 }

    func makeGeometry() -> SCNGeometry {
        let count = vertexCount
        let positionData = Data(bytes: positions, count: positions.count * MemoryLayout<Float>.size)
        let normalData = Data(bytes: normals, count: normals.count * MemoryLayout<Float>.size)
        let indexData = Data(bytes: indices, count: indices.count * MemoryLayout<UInt32>.size)
        let vertexSource = SCNGeometrySource(
            data: positionData, semantic: .vertex, vectorCount: count, usesFloatComponents: true,
            componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let normalSource = SCNGeometrySource(
            data: normalData, semantic: .normal, vectorCount: count, usesFloatComponents: true,
            componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let element = SCNGeometryElement(
            data: indexData, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: 4)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }

    static func load(url: URL) -> BinaryMesh? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 16,
              data.prefix(4) == Data("BST2".utf8) else { return nil }
        let header = data.subdata(in: 4..<16).withUnsafeBytes { raw in
            (raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian,
             raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian,
             raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian)
        }
        let vertexCount = Int(header.0), indexCount = Int(header.1)
        let hasWeights = header.2 & 1 == 1
        let floatBytes = vertexCount * 3 * MemoryLayout<Float>.size
        let indexBytes = indexCount * MemoryLayout<UInt32>.size
        let floatBlocks = hasWeights ? 3 : 2
        guard data.count == 16 + floatBlocks * floatBytes + indexBytes, indexCount % 3 == 0 else { return nil }

        func floats(at offset: Int) -> [Float] {
            data.subdata(in: offset..<(offset + floatBytes)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        var mesh = BinaryMesh()
        mesh.positions = floats(at: 16)
        mesh.normals = floats(at: 16 + floatBytes)
        if hasWeights { mesh.weights = floats(at: 16 + 2 * floatBytes) }
        let start = 16 + floatBlocks * floatBytes
        mesh.indices = data.subdata(in: start..<(start + indexBytes)).withUnsafeBytes {
            Array($0.bindMemory(to: UInt32.self))
        }
        guard let maxIndex = mesh.indices.max(), Int(maxIndex) < vertexCount else { return nil }
        return mesh
    }
}

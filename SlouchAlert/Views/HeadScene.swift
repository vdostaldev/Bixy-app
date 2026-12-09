import SceneKit
import UIKit
import simd

/// Builds the 3D bust: one mesh, skinned with three bones (torso, base of the
/// neck, top of the neck). A head rotation is split between the two neck
/// joints, so the neck bends and the head travels forward like a real slouch
/// instead of spinning around its own centre. Shoulders and chest stay still.
///
/// Model: Resources/Models/Bust.mesh (binary), made by tools/prepare_bust.py (see README
/// for its source and licence). Units: 5 per metre, origin at the top of the
/// neck, Y up, facing +Z. The body continues below the screen's control panel, which
/// blurs it.
///
/// Earbuds: Resources/Models/AirPod.obj, one right-ear bud already positioned
/// in bust coordinates. The left bud is its mirror image. Without the file no
/// earbuds are shown.
final class HeadRig {
    static let shared = HeadRig()

    static let background = UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1)

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let neckBone = SCNNode()
    let headBone = SCNNode()

    /// Joint positions in model units: base of the neck (C7) and top (atlas).
    private static let neckJoint = SIMD3<Float>(0, -0.60, -0.08)
    private static let headJoint = SIMD3<Float>(0, -0.03, -0.03)
    /// Share of a head rotation taken by the lower neck joint.
    private static let neckShare: Float = 0.6
    /// Three-quarter view: the bust is turned toward the left of the screen,
    /// so a forward slouch reads clearly in near-profile.
    private static let bodyYaw: Float = -0.95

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

        let rig = SCNNode()
        rig.name = "rig"
        rig.simdEulerAngles = SIMD3<Float>(0, Self.bodyYaw, 0)
        scene.rootNode.addChildNode(rig)

        let torsoBone = SCNNode()
        torsoBone.name = "torso"
        rig.addChildNode(torsoBone)

        neckBone.name = "neck"
        neckBone.simdPosition = Self.neckJoint
        torsoBone.addChildNode(neckBone)

        headBone.name = "head"
        headBone.simdPosition = Self.headJoint - Self.neckJoint
        neckBone.addChildNode(headBone)

        if let mesh = Self.loadSkinnedMesh(torso: torsoBone, neck: neckBone, head: headBone) {
            rig.addChildNode(mesh)
        } else {
            addFallbackHead()
        }
        addEarbuds()

        setUpCamera()
        setUpLights()
    }

    // MARK: Model loading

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
              let obj = OBJMesh.loadBinary(url: url) else { return nil }

        let count = obj.vertexCount
        let geometry = obj.makeGeometry()
        geometry.materials = [skinMaterial]

        // Measured along y + 0.2 z: the neck ramp starts above the collarbones
        // and trapezius, the head ramp just under the jaw. Away from the neck
        // (|x| large, below the jaw) nothing follows, so shoulders never move.
        var weights = [Float](repeating: 0, count: count * 3)
        var boneIndices = [UInt16](repeating: 0, count: count * 3)
        for i in 0..<count {
            let x = abs(obj.positions[i * 3])
            let y = obj.positions[i * 3 + 1]
            let z = obj.positions[i * 3 + 2]
            let t = y + 0.2 * z
            let falloff = 1 - smoothstep(0.45, 0.75, x) * (1 - smoothstep(-0.5, -0.3, y))
            let followsNeck = smoothstep(-0.70, -0.40, t) * falloff
            let followsHead = min(smoothstep(-0.30, -0.08, t), followsNeck)
            weights[i * 3] = 1 - followsNeck
            weights[i * 3 + 1] = followsNeck - followsHead
            weights[i * 3 + 2] = followsHead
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
        guard let url = Bundle.main.url(forResource: "AirPod", withExtension: "obj"),
              let obj = OBJMesh.load(url: url) else { return }
        let geometry = obj.makeGeometry()
        geometry.materials = [Self.earbudMaterial]
        for side: Float in [1, -1] {
            let bud = SCNNode(geometry: geometry)
            bud.name = side > 0 ? "airpod-right" : "airpod-left"
            bud.simdScale = SIMD3<Float>(side, 1, 1)
            bud.simdPosition = -Self.headJoint // model coordinates under the head bone
            headBone.addChildNode(bud)
        }
    }

    /// Matte white, slightly glossier than the skin so the buds read as plastic.
    private static var earbudMaterial: SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.97, alpha: 1)
        m.roughness.contents = 0.42
        m.metalness.contents = 0.0
        m.isDoubleSided = true
        return m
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

        let shoulders = SCNNode(geometry: SCNCapsule(capRadius: 0.45, height: 2.6))
        shoulders.geometry?.materials = [Self.skinMaterial]
        shoulders.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
        shoulders.position = SCNVector3(0, -1.0, 0)
        scene.rootNode.addChildNode(shoulders)
    }

    // MARK: Camera and lights

    private func setUpCamera() {
        let camera = SCNCamera()
        // Fixed width, so the shoulders fit on every phone; taller screens just
        // show more of the (blurred) chest below.
        camera.projectionDirection = .horizontal
        // Telephoto: far away with a narrow lens, so the face is not bulged by
        // perspective the way a close wide-angle camera would. About 2.2 units
        // of width (head and shoulders) are visible.
        camera.fieldOfView = 9
        camera.zNear = 6
        camera.zFar = 24
        cameraNode.camera = camera
        // Level camera; the head sits a little above the middle of the screen.
        cameraNode.position = SCNVector3(0, -0.15, 14.0)
        cameraNode.look(at: SCNVector3(0, -0.15, 0))
        scene.rootNode.addChildNode(cameraNode)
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

private func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

/// Minimal OBJ reader for `v`, `vn` and triangular `f a//a` lines where
/// positions and normals share indices (the format written by tools/prepare_bust.py).
struct OBJMesh {
    var positions: [Float] = []
    var normals: [Float] = []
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

    /// Binary mesh written by tools/prepare_bust.py: "BST1", vertex count,
    /// index count (UInt32 LE), then Float32 positions, Float32 normals, UInt32 indices.
    static func loadBinary(url: URL) -> OBJMesh? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 12,
              data.prefix(4) == Data("BST1".utf8) else { return nil }
        let header = data.subdata(in: 4..<12).withUnsafeBytes { raw in
            (raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian,
             raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian)
        }
        let vertexCount = Int(header.0), indexCount = Int(header.1)
        let floatBytes = vertexCount * 3 * MemoryLayout<Float>.size
        let indexBytes = indexCount * MemoryLayout<UInt32>.size
        guard data.count == 12 + 2 * floatBytes + indexBytes, indexCount % 3 == 0 else { return nil }

        func floats(at offset: Int) -> [Float] {
            data.subdata(in: offset..<(offset + floatBytes)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        var mesh = OBJMesh()
        mesh.positions = floats(at: 12)
        mesh.normals = floats(at: 12 + floatBytes)
        let start = 12 + 2 * floatBytes
        mesh.indices = data.subdata(in: start..<(start + indexBytes)).withUnsafeBytes {
            Array($0.bindMemory(to: UInt32.self))
        }
        guard let maxIndex = mesh.indices.max(), Int(maxIndex) < vertexCount else { return nil }
        return mesh
    }

    static func load(url: URL) -> OBJMesh? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var mesh = OBJMesh()
        mesh.positions.reserveCapacity(30_000)
        mesh.normals.reserveCapacity(30_000)
        mesh.indices.reserveCapacity(50_000)

        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("v ") {
                let parts = line.split(separator: " ")
                guard parts.count >= 4 else { continue }
                for k in 1...3 { mesh.positions.append(Float(parts[k]) ?? 0) }
            } else if line.hasPrefix("vn ") {
                let parts = line.split(separator: " ")
                guard parts.count >= 4 else { continue }
                for k in 1...3 { mesh.normals.append(Float(parts[k]) ?? 0) }
            } else if line.hasPrefix("f ") {
                let parts = line.split(separator: " ").dropFirst()
                guard parts.count == 3 else { continue }
                for token in parts {
                    let first = token.split(separator: "/", omittingEmptySubsequences: true).first ?? token
                    guard let index = UInt32(first), index > 0 else { return nil }
                    mesh.indices.append(index - 1)
                }
            }
        }

        guard mesh.vertexCount > 0, mesh.normals.count == mesh.positions.count,
              let maxIndex = mesh.indices.max(), Int(maxIndex) < mesh.vertexCount else { return nil }
        return mesh
    }
}

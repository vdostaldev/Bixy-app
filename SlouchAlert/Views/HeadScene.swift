import SceneKit
import UIKit
import simd

/// Builds the 3D bust: one mesh, skinned with two bones so that only the head
/// and upper neck turn while the shoulders stay still.
///
/// Default model: Resources/Models/Head.obj (see README for its source).
/// To use your own model instead, add a file named `Head.usdz` to
/// SlouchAlert/Resources/Models/. It is then rotated as a whole around the neck.
///
/// Earbuds: Resources/Models/AirPod.obj, one right-ear bud already positioned
/// in head-model coordinates (made by tools/prepare_airpod.py from a downloaded
/// model). The left bud is its mirror image. Without the file no earbuds are shown.
final class HeadRig {
    static let shared = HeadRig()

    static let background = UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1)

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let headBone = SCNNode()

    /// Rotation centre (upper neck) in model coordinates.
    private let pivot = SIMD3<Float>(0, -0.05, -0.08)

    private init() {
        scene.background.contents = HeadRig.background

        let rig = SCNNode()
        rig.name = "rig"
        scene.rootNode.addChildNode(rig)

        let torsoBone = SCNNode()
        torsoBone.name = "torso"
        rig.addChildNode(torsoBone)

        headBone.name = "head"
        headBone.simdPosition = pivot
        torsoBone.addChildNode(headBone)

        if let custom = Self.loadCustomModel() {
            custom.simdPosition -= pivot
            headBone.addChildNode(custom)
        } else if let mesh = Self.loadSkinnedMesh(torso: torsoBone, head: headBone, pivot: pivot) {
            rig.addChildNode(mesh)
            addEarbuds()
        } else {
            addFallbackHead()
        }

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

    private static func loadSkinnedMesh(torso: SCNNode, head: SCNNode, pivot: SIMD3<Float>) -> SCNNode? {
        guard let url = Bundle.main.url(forResource: "Head", withExtension: "obj"),
              let obj = OBJMesh.load(url: url) else { return nil }

        let count = obj.vertexCount
        let geometry = obj.makeGeometry()
        geometry.materials = [skinMaterial]

        // Head weight blends from 0 (lower neck) to 1 (jaw and skull) along a
        // plane tilted so the chin is fully on the head bone.
        var weights = [Float](repeating: 0, count: count * 2)
        var boneIndices = [UInt16](repeating: 0, count: count * 2)
        for i in 0..<count {
            let y = obj.positions[i * 3 + 1]
            let z = obj.positions[i * 3 + 2]
            let t = y + 0.5 * z
            let w = smoothstep(-0.25, 0.08, t)
            weights[i * 2] = w          // head
            weights[i * 2 + 1] = 1 - w  // torso
            boneIndices[i * 2] = 1
            boneIndices[i * 2 + 1] = 0
        }
        let weightSource = SCNGeometrySource(
            data: Data(bytes: weights, count: weights.count * MemoryLayout<Float>.size),
            semantic: .boneWeights, vectorCount: count, usesFloatComponents: true,
            componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        let indexSource = SCNGeometrySource(
            data: Data(bytes: boneIndices, count: boneIndices.count * MemoryLayout<UInt16>.size),
            semantic: .boneIndices, vectorCount: count, usesFloatComponents: false,
            componentsPerVector: 2, bytesPerComponent: 2, dataOffset: 0, dataStride: 4)

        let inverseBind = [
            NSValue(scnMatrix4: SCNMatrix4Identity),
            NSValue(scnMatrix4: SCNMatrix4MakeTranslation(-pivot.x, -pivot.y, -pivot.z)),
        ]
        let skinner = SCNSkinner(
            baseGeometry: geometry, bones: [torso, head],
            boneInverseBindTransforms: inverseBind,
            boneWeights: weightSource, boneIndices: indexSource)
        skinner.skeleton = torso

        let node = SCNNode(geometry: geometry)
        node.name = "bust"
        node.skinner = skinner
        return node
    }

    private static func loadCustomModel() -> SCNNode? {
        guard let url = Bundle.main.url(forResource: "Head", withExtension: "usdz"),
              let source = try? SCNScene(url: url, options: nil) else { return nil }
        let container = SCNNode()
        for child in source.rootNode.childNodes {
            container.addChildNode(child.clone())
        }
        container.enumerateHierarchy { node, _ in
            node.geometry?.materials = [skinMaterial]
        }
        // Normalise to the default model's size and placement.
        let (minB, maxB) = container.boundingBox
        let height = max(0.001, maxB.y - minB.y)
        let scale = 1.55 / height
        let wrapper = SCNNode()
        container.scale = SCNVector3(scale, scale, scale)
        container.position = SCNVector3(
            -(minB.x + maxB.x) / 2 * scale,
            -0.62 - minB.y * scale,
            -(minB.z + maxB.z) / 2 * scale)
        wrapper.addChildNode(container)
        return wrapper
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
            bud.simdPosition = -pivot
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
        let headGeo = SCNSphere(radius: 0.42)
        headGeo.segmentCount = 64
        headGeo.materials = [Self.skinMaterial]
        let head = SCNNode(geometry: headGeo)
        head.scale = SCNVector3(0.85, 1.05, 0.95)
        head.simdPosition = SIMD3<Float>(0, 0.45, 0) - pivot
        headBone.addChildNode(head)

        let nose = SCNNode(geometry: SCNCone(topRadius: 0.0, bottomRadius: 0.07, height: 0.16))
        nose.geometry?.materials = [Self.skinMaterial]
        nose.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
        nose.simdPosition = SIMD3<Float>(0, 0.38, 0.42) - pivot
        headBone.addChildNode(nose)

        let shoulders = SCNNode(geometry: SCNCapsule(capRadius: 0.3, height: 1.4))
        shoulders.geometry?.materials = [Self.skinMaterial]
        shoulders.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
        shoulders.position = SCNVector3(0, -0.45, -0.05)
        scene.rootNode.addChildNode(shoulders)
        addEarbuds()
    }

    // MARK: Camera and lights

    private func setUpCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 30
        camera.zNear = 0.1
        camera.zFar = 20
        cameraNode.camera = camera
        // Far enough back that the shoulders fit the width and the skull stays
        // clear of the Dynamic Island.
        cameraNode.position = SCNVector3(0, 0.5, 3.9)
        cameraNode.look(at: SCNVector3(0, 0.32, 0))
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
            node.look(at: SCNVector3(0, 0.2, 0))
            scene.rootNode.addChildNode(node)
        }
        directional(950, from: SCNVector3(-2.0, 2.6, 3.0))   // key
        directional(320, from: SCNVector3(3.0, 0.4, 2.0))    // fill
        directional(650, from: SCNVector3(0.8, 2.4, -3.0))   // rim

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
/// positions and normals share indices (the format written by tools/prepare_head.py).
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

import Foundation
import simd

/// Latest head orientation for the 3D view, written by the motion queue and
/// read by the SceneKit render thread. No SwiftUI updates involved.
final class HeadPoseStore {
    private let lock = NSLock()
    private var orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    func set(_ q: simd_quatf) {
        lock.lock()
        orientation = q
        lock.unlock()
    }

    func get() -> simd_quatf {
        lock.lock()
        defer { lock.unlock() }
        return orientation
    }
}

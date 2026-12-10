import Foundation

public enum PoseSignature {
    public static let sameAngleThreshold = 25.0
    public static let armsOutHorizontalTolerance = 30.0

    public struct Signature: Sendable, Equatable {
        public let leftUpperArm: Double?
        public let leftForearm: Double?
        public let rightUpperArm: Double?
        public let rightForearm: Double?
        public let leftWristUp: Bool?
        public let rightWristUp: Bool?

        fileprivate var angles: [Double?] { [leftUpperArm, leftForearm, rightUpperArm, rightForearm] }
        fileprivate var wristsUp: [Bool?] { [leftWristUp, rightWristUp] }
    }

    public static func signature(from joints: PoseJoints?) -> Signature? {
        guard let joints, let neck = joints.neck, let hip = joints.hip,
              let leftShoulder = joints.leftShoulder, let rightShoulder = joints.rightShoulder,
              joints.leftElbow != nil || joints.rightElbow != nil else { return nil }
        let torso = (x: hip.x - neck.x, y: hip.y - neck.y)
        guard torso.x * torso.x + torso.y * torso.y > 1e-12 else { return nil }
        func angle(_ from: UnitPoint, _ to: UnitPoint) -> Double? {
            let arm = (x: to.x - from.x, y: to.y - from.y)
            guard arm.x * arm.x + arm.y * arm.y > 1e-12 else { return nil }
            let radians = atan2(torso.x * arm.y - torso.y * arm.x, torso.x * arm.x + torso.y * arm.y)
            return radians * 180 / .pi
        }
        func up(_ wrist: UnitPoint?, _ shoulder: UnitPoint) -> Bool? {
            wrist.map { $0.y < shoulder.y }
        }
        return Signature(
            leftUpperArm: joints.leftElbow.flatMap { angle(leftShoulder, $0) },
            leftForearm: joints.leftElbow.flatMap { elbow in joints.leftWrist.flatMap { angle(elbow, $0) } },
            rightUpperArm: joints.rightElbow.flatMap { angle(rightShoulder, $0) },
            rightForearm: joints.rightElbow.flatMap { elbow in joints.rightWrist.flatMap { angle(elbow, $0) } },
            leftWristUp: up(joints.leftWrist, leftShoulder),
            rightWristUp: up(joints.rightWrist, rightShoulder)
        )
    }

    /// Ordinary standing with the arms down is not a pose anyone notices twice; every such pair matched
    /// (6,647 pairs on the IMG roll). Only a pose that reads as a gesture can repeat.
    public static let distinctiveArmAngle = 45.0

    public static func distinctive(_ s: Signature) -> Bool {
        let raised = [s.leftUpperArm, s.rightUpperArm].compactMap { $0 }.contains { abs($0) >= distinctiveArmAngle }
        return raised || s.leftWristUp == true || s.rightWristUp == true
    }

    public static func same(_ a: Signature, _ b: Signature) -> Bool {
        guard distinctive(a), distinctive(b), a.wristsUp == b.wristsUp else { return false }
        let differences = zip(a.angles, b.angles).compactMap { lhs, rhs -> Double? in
            guard let lhs, let rhs else { return nil }
            return angularDifference(lhs, rhs)
        }
        guard !differences.isEmpty else { return false }
        return differences.reduce(0, +) / Double(differences.count) < sameAngleThreshold
    }

    public static func armsOut(_ signature: Signature) -> Bool {
        guard let left = signature.leftUpperArm, let right = signature.rightUpperArm else { return false }
        let horizontal = 90.0
        return abs(abs(left) - horizontal) <= armsOutHorizontalTolerance
            && abs(abs(right) - horizontal) <= armsOutHorizontalTolerance
    }

    private static func angularDifference(_ a: Double, _ b: Double) -> Double {
        let delta = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(delta, 360 - delta)
    }
}

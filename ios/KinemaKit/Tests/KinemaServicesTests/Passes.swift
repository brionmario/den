@testable import KinemaServices

/** The providers as the tests ask them: a pass and where the computer passes calls on. */
extension Tmdb {
    convenience init(token: @escaping @Sendable () -> String?, base: String) {
        self.init(via: { token().map { Via(base: base, token: $0) } })
    }
}

/// Minimal arbitrary-precision signed integer for exact money arithmetic.
///
/// Persisted amounts never go through `Double` or `Decimal`. Values here stay
/// small (a few hundred bits), so simple schoolbook algorithms are enough.
public struct BigInt: Sendable, Hashable, Comparable, CustomStringConvertible {
  /// Little-endian base-2^32 limbs without trailing zero limbs. Zero is `[]`.
  fileprivate var limbs: [UInt32]
  /// Sign of a non-zero value. Always `false` for zero.
  public private(set) var isNegative: Bool

  public static let zero = BigInt(limbs: [], negative: false)

  fileprivate init(limbs: [UInt32], negative: Bool) {
    var trimmed = limbs
    while trimmed.last == 0 { trimmed.removeLast() }
    self.limbs = trimmed
    self.isNegative = trimmed.isEmpty ? false : negative
  }

  public init(_ value: Int64) {
    let magnitude = value.magnitude
    self.init(
      limbs: [UInt32(truncatingIfNeeded: magnitude), UInt32(truncatingIfNeeded: magnitude >> 32)],
      negative: value < 0)
  }

  public init(_ value: Int) { self.init(Int64(value)) }

  /// Parses an optional `-` followed by ASCII digits only.
  public init?(_ text: some StringProtocol) {
    var digits = Substring(text)
    var negative = false
    if digits.first == "-" {
      negative = true
      digits = digits.dropFirst()
    }
    guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isWholeNumber }) else { return nil }
    var result = BigInt.zero
    let ten = BigInt(10)
    for digit in digits {
      result = result * ten + BigInt(Int64(digit.wholeNumberValue!))
    }
    self.init(limbs: result.limbs, negative: negative)
  }

  public var isZero: Bool { limbs.isEmpty }
  public var magnitude: BigInt { BigInt(limbs: limbs, negative: false) }

  /// The value as `Int64`, or `nil` when it does not fit.
  public var int64Value: Int64? {
    guard limbs.count <= 2 else { return nil }
    var unsigned: UInt64 = 0
    for (index, limb) in limbs.enumerated() { unsigned |= UInt64(limb) << (32 * UInt64(index)) }
    if isNegative {
      if unsigned <= UInt64(Int64.max) { return -Int64(unsigned) }
      return unsigned == UInt64(Int64.max) + 1 ? Int64.min : nil
    }
    return unsigned <= UInt64(Int64.max) ? Int64(unsigned) : nil
  }

  public var description: String {
    if isZero { return "0" }
    var chunks: [UInt32] = []
    var rest = magnitude
    let billion = BigInt(1_000_000_000)
    while !rest.isZero {
      let (quotient, remainder) = rest.quotientAndRemainder(dividingBy: billion)
      chunks.append(remainder.limbs.first ?? 0)
      rest = quotient
    }
    var text = isNegative ? "-" : ""
    text += String(chunks.last!)
    for chunk in chunks.dropLast().reversed() {
      let part = String(chunk)
      text += String(repeating: "0", count: 9 - part.count) + part
    }
    return text
  }

  // MARK: Magnitude helpers

  private static func compareMagnitudes(_ a: [UInt32], _ b: [UInt32]) -> Int {
    if a.count != b.count { return a.count < b.count ? -1 : 1 }
    for index in stride(from: a.count - 1, through: 0, by: -1) where a[index] != b[index] {
      return a[index] < b[index] ? -1 : 1
    }
    return 0
  }

  private static func addMagnitudes(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
    var result: [UInt32] = []
    result.reserveCapacity(max(a.count, b.count) + 1)
    var carry: UInt64 = 0
    for index in 0..<max(a.count, b.count) {
      let sum = UInt64(index < a.count ? a[index] : 0) + UInt64(index < b.count ? b[index] : 0) + carry
      result.append(UInt32(truncatingIfNeeded: sum))
      carry = sum >> 32
    }
    if carry > 0 { result.append(UInt32(carry)) }
    return result
  }

  /// Requires `a >= b`.
  private static func subtractMagnitudes(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
    var result: [UInt32] = []
    result.reserveCapacity(a.count)
    var borrow: Int64 = 0
    for index in 0..<a.count {
      var difference = Int64(a[index]) - Int64(index < b.count ? b[index] : 0) - borrow
      if difference < 0 {
        difference += 1 << 32
        borrow = 1
      } else {
        borrow = 0
      }
      result.append(UInt32(difference))
    }
    return result
  }

  private static func multiplyMagnitudes(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
    if a.isEmpty || b.isEmpty { return [] }
    var result = [UInt32](repeating: 0, count: a.count + b.count)
    for i in 0..<a.count {
      var carry: UInt64 = 0
      for j in 0..<b.count {
        let product = UInt64(a[i]) * UInt64(b[j]) + UInt64(result[i + j]) + carry
        result[i + j] = UInt32(truncatingIfNeeded: product)
        carry = product >> 32
      }
      result[i + b.count] = UInt32(carry)
    }
    return result
  }

  private var bitWidth: Int { limbs.isEmpty ? 0 : limbs.count * 32 - limbs.last!.leadingZeroBitCount }

  private func bit(_ index: Int) -> Bool { (limbs[index / 32] >> UInt32(index % 32)) & 1 == 1 }

  // MARK: Arithmetic

  public static func + (lhs: BigInt, rhs: BigInt) -> BigInt {
    if lhs.isNegative == rhs.isNegative {
      return BigInt(limbs: addMagnitudes(lhs.limbs, rhs.limbs), negative: lhs.isNegative)
    }
    if compareMagnitudes(lhs.limbs, rhs.limbs) >= 0 {
      return BigInt(limbs: subtractMagnitudes(lhs.limbs, rhs.limbs), negative: lhs.isNegative)
    }
    return BigInt(limbs: subtractMagnitudes(rhs.limbs, lhs.limbs), negative: rhs.isNegative)
  }

  public static prefix func - (value: BigInt) -> BigInt {
    BigInt(limbs: value.limbs, negative: !value.isNegative)
  }

  public static func - (lhs: BigInt, rhs: BigInt) -> BigInt { lhs + -rhs }

  public static func * (lhs: BigInt, rhs: BigInt) -> BigInt {
    BigInt(limbs: multiplyMagnitudes(lhs.limbs, rhs.limbs), negative: lhs.isNegative != rhs.isNegative)
  }

  /// Truncating division, like Swift's integer `/` and `%`.
  public func quotientAndRemainder(dividingBy divisor: BigInt) -> (quotient: BigInt, remainder: BigInt) {
    precondition(!divisor.isZero, "division by zero")
    if BigInt.compareMagnitudes(limbs, divisor.limbs) < 0 { return (.zero, self) }
    var quotient = [UInt32](repeating: 0, count: limbs.count)
    var remainder = BigInt.zero
    let one = BigInt(1)
    let divisorMagnitude = divisor.magnitude
    for index in stride(from: bitWidth - 1, through: 0, by: -1) {
      remainder = remainder + remainder
      if bit(index) { remainder = remainder + one }
      if BigInt.compareMagnitudes(remainder.limbs, divisorMagnitude.limbs) >= 0 {
        remainder = remainder - divisorMagnitude
        quotient[index / 32] |= 1 << UInt32(index % 32)
      }
    }
    return (
      BigInt(limbs: quotient, negative: isNegative != divisor.isNegative),
      BigInt(limbs: remainder.limbs, negative: isNegative)
    )
  }

  /// Rounds `self / divisor` to the nearest integer; ties go away from zero.
  public func dividedRoundingHalfAwayFromZero(by divisor: BigInt) -> BigInt {
    let numerator = magnitude
    let denominator = divisor.magnitude
    var (quotient, remainder) = numerator.quotientAndRemainder(dividingBy: denominator)
    if BigInt.compareMagnitudes((remainder + remainder).limbs, denominator.limbs) >= 0 {
      quotient = quotient + BigInt(1)
    }
    return isNegative != divisor.isNegative ? -quotient : quotient
  }

  public static func < (lhs: BigInt, rhs: BigInt) -> Bool {
    if lhs.isNegative != rhs.isNegative { return lhs.isNegative }
    let order = compareMagnitudes(lhs.limbs, rhs.limbs)
    return lhs.isNegative ? order > 0 : order < 0
  }
}

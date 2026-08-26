/*
See LICENSE folder for this sample’s licensing information.

Abstract:
Utilities for dealing with recognized strings
*/

import Foundation

private let tdThreeFirstRegex = "P[A-Z0-9<][A-Z<]{3}[A-Z0-9<]{39}"
// Allow OCR O/0 confusion in date/check fields; sex may be M/F/X/<.
private let tdThreeSecondRegex =
  "[A-Z0-9<]{9}[0-9O][A-Z<]{3}[0-9O]{7}[MFX<][0-9O]{7}[A-Z0-9<]{14}[0-9O]{2}"

// TD1 (3 lines × 30 chars). Issuing state / nationality allow `<` filler (e.g. `D<<`).
private let tdOneFirstRegex = "[ACI][A-Z0-9<][A-Z<]{3}[A-Z0-9<]{25}"
private let tdOneSecondRegex = "[0-9O]{6}[0-9O][MFX<][0-9O]{6}[0-9O][A-Z<]{3}[A-Z0-9<]{11}[0-9O]"
// Name line must contain `<<` (surname/given-name separator). Without this,
// Vision often matches printed card text (e.g. "REPUBLIC OF TURKIYE...") as line 3,
// and TD1 checksums do not cover the name line so those false positives would pass.
private let tdOneThirdRegex = "[A-Z0-9<]*<<[A-Z0-9<]*"

func calcCheckDigit(_ value: String) -> String {
  let uppercaseLetters = CharacterSet.uppercaseLetters
  let digits = CharacterSet.decimalDigits
  let weights = [7, 3, 1]
  var total = 0
    
  for (index, character) in value.enumerated() {
    let unicodeScalar = character.unicodeScalars.first!
    let charValue: Int
  
    if uppercaseLetters.contains(unicodeScalar) {
      charValue = Int(10 + unicodeScalar.value) - 65
    } else if digits.contains(unicodeScalar) {
      charValue = Int(String(character))!
    } else if character == "<" {
      charValue = 0
    } else {
      return "<"
    }
  
    total += (charValue * weights[index % 3])
  }
  total = total % 10
  return String(total)
}

func validateTd3Mrz(_ mrz: String) -> Bool {
  let compact = mrz.replacingOccurrences(of: "\n", with: "")
  guard compact.count == 88 else { return false }

  let line2 = normalizeTd3DigitFields(String(compact.suffix(44)))

  let documentNumberWithCheck = String(line2.prefix(10))
  let birthDateWithCheck = String(line2.dropFirst(13).prefix(7))
  let expiryDateWithCheck = String(line2.dropFirst(21).prefix(7))
  let optionalDataWithCheck = String(line2.dropFirst(28).prefix(15))
  let compositeCheck = String(line2.suffix(1))

  // ICAO 9303-4: composite over positions 1–10, 14–20, 22–43 of line 2.
  let compositeSource =
    documentNumberWithCheck +
    birthDateWithCheck +
    expiryDateWithCheck +
    optionalDataWithCheck

  if calcCheckDigit(String(documentNumberWithCheck.prefix(9))) != String(documentNumberWithCheck.suffix(1)) {
    return false
  }
  if calcCheckDigit(String(birthDateWithCheck.prefix(6))) != String(birthDateWithCheck.suffix(1)) {
    return false
  }
  if calcCheckDigit(String(expiryDateWithCheck.prefix(6))) != String(expiryDateWithCheck.suffix(1)) {
    return false
  }
  if calcCheckDigit(compositeSource) != compositeCheck {
    return false
  }
  return true
}

/// OCR often reads `0` as `O` in TD3 numeric fields (check digits / dates).
private func normalizeTd3DigitFields(_ line2: String) -> String {
  guard line2.count == 44 else { return line2 }
  var chars = Array(line2)
  // Check digit positions and date digits: 10, 14-20, 22-28, 43-44 (1-based) → 0-based 9, 13-19, 21-27, 42-43
  let digitIndexes = [9] + Array(13...19) + Array(21...27) + [42, 43]
  for i in digitIndexes where i < chars.count {
    if chars[i] == "O" {
      chars[i] = "0"
    }
  }
  return String(chars)
}

/// Backward-compatible alias for TD3 validation.
func validateMRZ(_ mrz: String) -> Bool {
  return validateTd3Mrz(mrz)
}

/// ICAO 9303-5 TD1 checksums: document number, birth date, expiry, composite.
func validateTd1Mrz(_ mrz: String) -> Bool {
  let compact = mrz.replacingOccurrences(of: "\n", with: "")
  guard compact.count == 90 else { return false }

  let line1 = String(compact.prefix(30))
  let line2 = String(compact.dropFirst(30).prefix(30))

  // Line 1 positions 6–14 (document number) vs check at 15 (1-based).
  let documentNumber = String(line1.dropFirst(5).prefix(9))
  let documentNumberCheck = String(line1.dropFirst(14).prefix(1))
  if calcCheckDigit(documentNumber) != documentNumberCheck {
    return false
  }

  // Line 2 positions 1–6 (birth) vs check at 7.
  let birthDate = String(line2.prefix(6))
  let birthDateCheck = String(line2.dropFirst(6).prefix(1))
  if calcCheckDigit(birthDate) != birthDateCheck {
    return false
  }

  // Line 2 positions 9–14 (expiry) vs check at 15.
  let expiryDate = String(line2.dropFirst(8).prefix(6))
  let expiryDateCheck = String(line2.dropFirst(14).prefix(1))
  if calcCheckDigit(expiryDate) != expiryDateCheck {
    return false
  }

  // Composite: line1 6–30 + line2 1–7 + 9–15 + 19–29 vs line2 position 30.
  let compositeSource =
    String(line1.dropFirst(5)) +
    String(line2.prefix(7)) +
    String(line2.dropFirst(8).prefix(7)) +
    String(line2.dropFirst(18).prefix(11))
  let compositeCheck = String(line2.suffix(1))
  if calcCheckDigit(compositeSource) != compositeCheck {
    return false
  }

  return true
}

extension String {
  var stripped: String {
    let okayChars = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ1234567890<")
    return self.filter {okayChars.contains($0) }
  }
}

/// OCR often confuses `I<` with `1<`, `1K`, or `IK` at the start of TD1 line 1.
private func normalizeTd1Line1Candidate(_ candidate: String) -> String? {
  guard candidate.count == 30 else { return nil }
  var chars = Array(candidate)

  // First char: digit 1 misread as I (document type I/A/C).
  if chars[0] == "1" {
    chars[0] = "I"
  }
  // Second char: K misread as `<` filler.
  if chars[1] == "K" {
    chars[1] = "<"
  }

  let normalized = String(chars)
  guard normalized.range(of: tdOneFirstRegex, options: .regularExpression) != nil else {
    return nil
  }
  return normalized
}

func parseTd3Mrz(from strings: [String]) -> String? {
  var firstCandidates: [String] = []
  var secondCandidates: [String] = []

  for string in strings {
    let normalized = string.uppercased().stripped
    guard normalized.count >= 44 else { continue }

    let chars = Array(normalized)
    for i in 0...(chars.count - 44) {
      let slice = String(chars[i..<(i + 44)])
      if slice.range(of: tdThreeFirstRegex, options: .regularExpression) != nil {
        firstCandidates.append(slice)
      }
      if slice.range(of: tdThreeSecondRegex, options: .regularExpression) != nil {
        secondCandidates.append(normalizeTd3DigitFields(slice))
      }
    }
  }

  // Prefer name lines that contain << (surname/given separator).
  let orderedFirst = firstCandidates.sorted {
    ($0.contains("<<") ? 1 : 0) > ($1.contains("<<") ? 1 : 0)
  }

  for first in orderedFirst {
    for second in secondCandidates {
      let combined = "\(first)\n\(second)"
      if validateTd3Mrz(combined) {
        return combined
      }
    }
  }

  return nil
}

func parseTd1Mrz(from strings: [String]) -> String? {
  var firstLine: String?
  var secondLine: String?
  var thirdCandidates: [String] = []

  for string in strings {
    let normalized = string.uppercased().stripped

    if firstLine == nil,
       let firstMatchRange = normalized.range(
         of: "[ACI1][A-Z0-9<K][A-Z<]{3}[A-Z0-9<]{25}",
         options: .regularExpression
       ) {
      let candidate = String(normalized[firstMatchRange])
      if let fixed = normalizeTd1Line1Candidate(candidate) {
        firstLine = fixed
      }
    }

    if secondLine == nil,
       let secondMatchRange = normalized.range(of: tdOneSecondRegex, options: .regularExpression) {
      let candidate = String(normalized[secondMatchRange])
      if candidate.count == 30 {
        secondLine = candidate
      }
    }

    if normalized.contains("<<") {
      if normalized.count == 30 {
        thirdCandidates.append(normalized)
      } else if normalized.count > 30 {
        let chars = Array(normalized)
        for i in 0...(chars.count - 30) {
          let slice = String(chars[i..<(i + 30)])
          if slice.range(of: tdOneThirdRegex, options: .regularExpression) != nil {
            thirdCandidates.append(slice)
          }
        }
      }
    }
  }

  guard let first = firstLine, let second = secondLine else { return nil }

  // Only accept exact 30-char name lines containing <<; skip lines already used as 1/2.
  let filtered = thirdCandidates.filter {
    $0.count == 30 && $0.contains("<<") && $0 != first && $0 != second
  }

  for third in filtered {
    let combined = "\(first)\n\(second)\n\(third)"
    if validateTd1Mrz(combined) {
      return combined
    }
  }

  return nil
}

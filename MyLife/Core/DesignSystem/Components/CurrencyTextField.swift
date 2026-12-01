//
//  CurrencyTextField.swift
//  MyLife
//
//  An amount field that formats while you type, Colombian style:
//  "1234567" → "$ 1.234.567"; a comma (or a "." typed at the end) starts
//  up to two decimals: "$ 1.234,50". AmountInput.minorUnits reads it back.
//

import SwiftUI

enum CurrencyFormatting {
    /// Formats `input` (what the field holds after a keystroke); `previous` tells
    /// a freshly typed "." (decimal mark) from the grouping dots already shown.
    nonisolated static func format(_ input: String, previous: String) -> String {
        let typedDot = input.hasSuffix(".") && input.count > previous.count
        var integerPart = input
        var decimals: String?
        if let comma = input.lastIndex(of: ",") {
            integerPart = String(input[..<comma])
            decimals = String(input[input.index(after: comma)...].filter(\.isNumber).prefix(2))
        } else if typedDot {
            integerPart = String(input.dropLast())
            decimals = ""
        }
        var digits = String(integerPart.filter(\.isNumber).drop { $0 == "0" })
        if digits.isEmpty {
            guard decimals != nil else { return "" }
            digits = "0"
        }
        return "$ " + group(digits) + (decimals.map { "," + $0 } ?? "")
    }

    /// "$ 1.234.567" for an amount in minor units (cents shown only when not zero).
    nonisolated static func text(minor: Int) -> String {
        let cents = minor % 100
        return "$ " + group(String(minor / 100)) + (cents == 0 ? "" : String(format: ",%02d", cents))
    }

    nonisolated private static func group(_ digits: String) -> String {
        var out: [Character] = []
        for (i, c) in digits.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(".") }
            out.append(c)
        }
        return String(out.reversed())
    }
}

struct CurrencyTextField: View {
    let title: String
    @Binding var text: String

    init(_ title: String, text: Binding<String>) {
        self.title = title
        _text = text
    }

    var body: some View {
        // Reformat after each change as a separate update: changing the value inside
        // the binding's setter isn't always redrawn by TextField (e.g. in a Form row).
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .monospacedDigit()
            .onChange(of: text) { old, new in
                let formatted = CurrencyFormatting.format(new, previous: old)
                if formatted != new { text = formatted }
            }
    }
}

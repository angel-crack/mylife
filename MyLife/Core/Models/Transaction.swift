//
//  Transaction.swift
//  MyLife
//

import Foundation

enum TransactionCategory: String, Codable, CaseIterable, Hashable {
    case food
    case transport
    case shopping
    case bills
    case entertainment
    case health
    case other

    var symbolName: String {
        switch self {
        case .food: return "fork.knife"
        case .transport: return "car.fill"
        case .shopping: return "bag.fill"
        case .bills: return "doc.text.fill"
        case .entertainment: return "tv.fill"
        case .health: return "cross.case.fill"
        case .other: return "questionmark.circle.fill"
        }
    }
}

/// A single expense or income entry.
struct Transaction: Identifiable, Codable, Hashable {
    let id: UUID
    let date: Date
    let amount: Decimal
    let currencyCode: String
    let category: TransactionCategory
    let merchant: String

    init(
        id: UUID = UUID(),
        date: Date,
        amount: Decimal,
        currencyCode: String = "USD",
        category: TransactionCategory,
        merchant: String
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.currencyCode = currencyCode
        self.category = category
        self.merchant = merchant
    }
}

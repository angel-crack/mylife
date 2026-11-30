//
//  ConditionRow.swift
//  MyLife
//
//  One "<field> <operation> <value>" line, shared by the rule editor and bulk edit.
//

import SwiftUI

struct ConditionRow: View {
    @Binding var condition: RuleCondition

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack {
                Picker("Field", selection: $condition.field) {
                    ForEach(RuleCondition.Field.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Picker("Match", selection: $condition.op) {
                    ForEach(RuleCondition.ops(for: condition.field), id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
            }
            TextField(condition.placeholder, text: $condition.value)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(condition.field == .amount ? .numbersAndPunctuation : .default)
                .font(AppTypography.body.monospaced())
        }
        .padding(.vertical, AppSpacing.xs)
        .onChange(of: condition.field) { _, field in
            // Keep the operation valid for the new field.
            let ops = RuleCondition.ops(for: field)
            if !ops.contains(condition.op) { condition.op = ops[0] }
        }
    }
}

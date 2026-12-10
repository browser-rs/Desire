import Foundation

/// 地址档案 CSV 导入的纯逻辑（v0.9.15 ①-1，Foundation-only）。
///
/// 每行一个档案；只要求姓名或地址至少有一项。不做地理编码/联网校验。
nonisolated enum AddressProfileImportCore {
    struct Record: Equatable, Sendable {
        var line: Int
        var label: String
        var givenName: String
        var familyName: String
        var email: String
        var phone: String
        var organization: String
        var streetAddress: String
        var city: String
        var state: String
        var zipCode: String
        var country: String
    }

    struct Issue: Equatable, Sendable {
        var line: Int
        var reason: String
    }

    struct Preview: Equatable, Sendable {
        var records: [Record]
        var issues: [Issue]
        var duplicateCount: Int
    }

    private static let givenAliases = ["givenname", "first name", "firstname", "given name"]
    private static let familyAliases = ["familyname", "last name", "lastname", "surname", "family name"]
    private static let emailAliases = ["email", "e-mail", "email address"]
    private static let phoneAliases = ["phone", "telephone", "phone number", "mobile"]
    private static let organizationAliases = ["organization", "company", "organisation"]
    private static let streetAliases = ["street", "street address", "address", "address1", "address 1"]
    private static let cityAliases = ["city", "town"]
    private static let stateAliases = ["state", "province", "region"]
    private static let zipAliases = ["zip", "zipcode", "zip code", "postal code", "postcode"]
    private static let countryAliases = ["country", "country code"]
    private static let labelAliases = ["label", "nickname", "title", "name"]

    static func preview(_ table: CSVTableCore.Table) -> Preview {
        let given = CSVTableCore.column(table, aliases: givenAliases)
        let family = CSVTableCore.column(table, aliases: familyAliases)
        let email = CSVTableCore.column(table, aliases: emailAliases)
        let phone = CSVTableCore.column(table, aliases: phoneAliases)
        let organization = CSVTableCore.column(table, aliases: organizationAliases)
        let street = CSVTableCore.column(table, aliases: streetAliases)
        let city = CSVTableCore.column(table, aliases: cityAliases)
        let state = CSVTableCore.column(table, aliases: stateAliases)
        let zip = CSVTableCore.column(table, aliases: zipAliases)
        let country = CSVTableCore.column(table, aliases: countryAliases)
        let label = CSVTableCore.column(table, aliases: labelAliases)

        var records: [Record] = []
        var issues: [Issue] = []
        var seen = Set<String>()
        var duplicates = 0

        for (offset, row) in table.rows.enumerated() {
            let line = offset + 2
            let record = Record(
                line: line,
                label: CSVTableCore.value(row, label),
                givenName: CSVTableCore.value(row, given),
                familyName: CSVTableCore.value(row, family),
                email: CSVTableCore.value(row, email),
                phone: CSVTableCore.value(row, phone),
                organization: CSVTableCore.value(row, organization),
                streetAddress: CSVTableCore.value(row, street),
                city: CSVTableCore.value(row, city),
                state: CSVTableCore.value(row, state),
                zipCode: CSVTableCore.value(row, zip),
                country: CSVTableCore.value(row, country))
            let hasName = !record.givenName.isEmpty || !record.familyName.isEmpty
            let hasAddress = !record.streetAddress.isEmpty || !record.city.isEmpty
            guard hasName || hasAddress else {
                issues.append(Issue(line: line, reason: "Missing both name and address"))
                continue
            }
            if !record.email.isEmpty, !isPlausibleEmail(record.email) {
                issues.append(Issue(line: line, reason: "Invalid email"))
                continue
            }
            let key = [record.label, record.givenName, record.familyName,
                       record.email, record.streetAddress, record.zipCode]
                .map { $0.lowercased() }
                .joined(separator: "|")
            guard seen.insert(key).inserted else {
                duplicates += 1
                continue
            }
            records.append(record)
        }
        return Preview(records: records, issues: issues, duplicateCount: duplicates)
    }

    static func isPlausibleEmail(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = text.firstIndex(of: "@"), at != text.startIndex else { return false }
        let domain = text[text.index(after: at)...]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }
}

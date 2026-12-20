import Foundation
import Contacts

struct ContactPayload: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let phones: [String]
    let emails: [String]
    let organization: String?
}

/// Contacts lookup used by the connector command dispatcher (`contacts.search`).
struct ContactsService {
    private let store = CNContactStore()

    func requestAccess() async throws {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        switch status {
        case .authorized:
            return
        case .denied, .restricted:
            throw NativeServiceError.permissionDenied("Contacts access is denied. Enable it in Settings > Quanty.")
        default:
            break
        }
        do {
            let granted = try await store.requestAccess(for: .contacts)
            if !granted {
                throw NativeServiceError.permissionDenied("Contacts access was not granted.")
            }
        } catch let error as NativeServiceError {
            throw error
        } catch {
            throw NativeServiceError.failed("Contacts permission failed: \(error.localizedDescription)")
        }
    }

    func search(query: String, limit: Int = 20) async throws -> [ContactPayload] {
        try await requestAccess()
        let keys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .givenName
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            request.predicate = CNContact.predicateForContacts(matchingName: trimmed)
        }

        var results: [ContactPayload] = []
        let maxResults = max(1, limit)
        do {
            try store.enumerateContacts(with: request) { contact, stop in
                let formatted = CNContactFormatter.string(from: contact, style: .fullName)
                let fallback = "\(contact.givenName) \(contact.familyName)".trimmingCharacters(in: .whitespacesAndNewlines)
                let name = (formatted?.isEmpty == false ? formatted : fallback) ?? "Unnamed contact"
                let payload = ContactPayload(
                    id: contact.identifier,
                    name: name.isEmpty ? "Unnamed contact" : name,
                    phones: contact.phoneNumbers.map { $0.value.stringValue },
                    emails: contact.emailAddresses.map { String($0.value) },
                    organization: contact.organizationName.isEmpty ? nil : contact.organizationName
                )
                results.append(payload)
                if results.count >= maxResults {
                    stop.pointee = true
                }
            }
        } catch {
            throw NativeServiceError.failed("Could not read contacts: \(error.localizedDescription)")
        }
        return results
    }
}

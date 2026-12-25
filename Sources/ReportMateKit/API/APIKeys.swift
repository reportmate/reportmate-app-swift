import Foundation

/// Field names from the generated API types. Reading a field through one of
/// these leaves the parsing as tolerant as before, and a field the API renames
/// no longer compiles.
enum APIKeys {
    typealias Settings = Components.Schemas.SettingsResponse.CodingKeys
    typealias Installs = Components.Schemas.InstallsVisibility.CodingKeys
    typealias Events = Components.Schemas.EventsResponse.CodingKeys
    typealias Event = Components.Schemas.FleetEvent.CodingKeys
    typealias Failures = Components.Schemas.IngestFailuresResponse.CodingKeys
    typealias Failure = Components.Schemas.IngestFailure.CodingKeys
    typealias FailureReason = Components.Schemas.IngestFailureReason.CodingKeys
    typealias FailureCounts = Components.Schemas.IngestFailureCounts.CodingKeys
}

extension JSONValue {
    subscript(field key: some CodingKey) -> JSONValue { self[key.stringValue] }
}

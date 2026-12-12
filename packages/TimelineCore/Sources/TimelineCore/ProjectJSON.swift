import Foundation

/// JSON facade for persistence. Decoding always returns the current schema
/// version, so callers never branch on the stored schema version.
public enum ProjectJSON {
    public static func encode(_ project: Project) throws -> Data {
        try JSONEncoder().encode(project)
    }

    public static func decode(_ data: Data) throws -> Project {
        try JSONDecoder().decode(Project.self, from: data)
    }

    /// Upgrades a stored project to the current schema and returns the JSON
    /// bytes to write back. Used by the v1/v2→v3 migration.
    public static func migrateToCurrent(_ data: Data) throws -> Data {
        try encode(decode(data))
    }
}

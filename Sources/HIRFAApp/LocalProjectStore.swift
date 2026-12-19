import Foundation

struct SavedCabinetProject: Codable, Identifiable {
    let id: UUID
    let name: String
    let height: String
    let width: String
    let depth: String
    let thickness: String

    init(name: String, height: String, width: String, depth: String, thickness: String) {
        self.id = UUID()
        self.name = name
        self.height = height
        self.width = width
        self.depth = depth
        self.thickness = thickness
    }
}

enum LocalProjectStore {
    private static let key = "hirfa.savedCabinetProjects"

    static func load() throws -> [SavedCabinetProject] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        do {
            return try JSONDecoder().decode([SavedCabinetProject].self, from: data)
        } catch {
            throw ProjectStoreError.unreadableData
        }
    }

    static func save(_ project: SavedCabinetProject) throws -> [SavedCabinetProject] {
        var projects = try load()
        projects.insert(project, at: 0)
        do {
            let data = try JSONEncoder().encode(projects)
            UserDefaults.standard.set(data, forKey: key)
            return projects
        } catch {
            throw ProjectStoreError.couldNotSave
        }
    }
}

enum ProjectStoreError: Error {
    case unreadableData
    case couldNotSave
}

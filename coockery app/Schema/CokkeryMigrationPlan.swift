import SwiftData

enum CokkeryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CokkerySchemaV1.self, CokkerySchemaV2.self]
        // Track B appends CokkerySchemaV3.self; Track C appends CokkerySchemaV4.self
    }
    static var stages: [MigrationStage] {
        [migrateV1toV2]
        // Track B appends migrateV2toV3; Track C appends migrateV3toV4
    }
    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV1.self,
        toVersion: CokkerySchemaV2.self
    )
}

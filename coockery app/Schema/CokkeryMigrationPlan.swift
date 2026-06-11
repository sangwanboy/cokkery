import SwiftData

enum CokkeryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CokkerySchemaV1.self, CokkerySchemaV2.self, CokkerySchemaV3.self,
         CokkerySchemaV4.self, CokkerySchemaV5.self]
    }
    static var stages: [MigrationStage] {
        [migrateV1toV2, migrateV2toV3, migrateV3toV4, migrateV4toV5]
    }
    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV1.self,
        toVersion: CokkerySchemaV2.self
    )
    static let migrateV2toV3 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV2.self,
        toVersion: CokkerySchemaV3.self
    )
    static let migrateV3toV4 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV3.self,
        toVersion: CokkerySchemaV4.self
    )
    static let migrateV4toV5 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV4.self,
        toVersion: CokkerySchemaV5.self
    )
}

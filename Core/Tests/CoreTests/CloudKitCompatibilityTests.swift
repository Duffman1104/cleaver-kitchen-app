import CoreData
import Foundation
import SwiftData
import Testing
@testable import Core

/// CloudKit-backed SwiftData rejects a schema at runtime (and stops syncing)
/// if any model breaks its rules. These checks catch that at test time.
@Suite("CloudKit schema compatibility")
struct CloudKitCompatibilityTests {
    private var model: NSManagedObjectModel {
        NSManagedObjectModel.makeManagedObjectModel(for: [
            Recipe.self, Ingredient.self, Step.self, ShoppingItem.self, Pantry.self, MealPlanDay.self, ShoppingStore.self,
        ])!
    }

    @Test("Every synced model is in the schema")
    func allModelsPresent() {
        let names = Set(model.entities.compactMap(\.name))
        #expect(names == ["Recipe", "Ingredient", "Step", "ShoppingItem", "Pantry", "MealPlanDay", "ShoppingStore"])
        #expect(SharedModelContainer.schema.entities.count == 7)
    }

    @Test("No unique constraints")
    func noUniqueConstraints() {
        for entity in model.entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name ?? "?") has a unique constraint")
        }
    }

    @Test("Every attribute is optional or has a default")
    func attributesOptionalOrDefaulted() {
        for entity in model.entities {
            for (name, attribute) in entity.attributesByName {
                #expect(attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name ?? "?").\(name) is required with no default")
            }
        }
    }

    @Test("Relationships are optional, have inverses, and never Deny")
    func relationships() {
        for entity in model.entities {
            for (name, relationship) in entity.relationshipsByName {
                #expect(relationship.isOptional, "\(entity.name ?? "?").\(name) must be optional")
                #expect(relationship.inverseRelationship != nil, "\(entity.name ?? "?").\(name) needs an inverse")
                #expect(relationship.deleteRule != .denyDeleteRule, "\(entity.name ?? "?").\(name) uses Deny")
                #expect(relationship.isOrdered == false, "\(entity.name ?? "?").\(name) is ordered")
            }
        }
    }

    @Test("Photos use external storage (CKAsset), not inline blobs")
    func imagesExternal() {
        let recipe = model.entitiesByName["Recipe"]!.attributesByName["heroImage"]!
        let step = model.entitiesByName["Step"]!.attributesByName["imageData"]!
        #expect(recipe.allowsExternalBinaryDataStorage)
        #expect(step.allowsExternalBinaryDataStorage)
    }

    @Test("2.3.1 store fields are additive and optional")
    func storeFields() {
        let storeID = model.entitiesByName["ShoppingItem"]!.attributesByName["storeID"]!
        #expect(storeID.isOptional)
        #expect(storeID.defaultValue == nil)
        let store = model.entitiesByName["ShoppingStore"]!
        for name in ["id", "name", "sortOrder", "createdAt"] {
            let attribute = store.attributesByName[name]!
            #expect(attribute.isOptional || attribute.defaultValue != nil, "ShoppingStore.\(name)")
        }
    }

    @Test("2.6.0 tag fields are additive and optional, and tags keep their default")
    func tagFields() {
        let recipe = model.entitiesByName["Recipe"]!
        for name in ["autoTags", "hiddenAutoTags", "autoTagsVersion"] {
            let attribute = recipe.attributesByName[name]!
            #expect(attribute.isOptional, "Recipe.\(name) must be optional")
            #expect(attribute.defaultValue == nil, "Recipe.\(name) must have no default")
        }
        let tags = recipe.attributesByName["tags"]!
        #expect(tags.isOptional || tags.defaultValue != nil)
    }

    @Test("Container id matches the entitlement")
    func containerID() {
        #expect(SharedModelContainer.cloudKitContainerID == "iCloud.com.bradwikholm.cleaver")
    }
}

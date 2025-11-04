const std = @import("std");
const Entity = @import("entity.zig").Entity;
const EntityAllocator = @import("entity.zig").EntityAllocator;
const components = @import("components.zig");
const ComponentType = components.ComponentType;

/// Generic component storage using hash map
fn ComponentStorage(comptime T: type) type {
    return struct {
        const Self = @This();
        
        data: std.AutoHashMap(u64, T),
        
        pub fn init(allocator: std.mem.Allocator) Self {
            return Self{
                .data = std.AutoHashMap(u64, T).init(allocator),
            };
        }
        
        pub fn deinit(self: *Self) void {
            self.data.deinit();
        }
        
        pub fn set(self: *Self, entity: Entity, value: T) !void {
            try self.data.put(entity.toU64(), value);
        }
        
        pub fn get(self: *Self, entity: Entity) ?*T {
            return self.data.getPtr(entity.toU64());
        }
        
        pub fn has(self: *Self, entity: Entity) bool {
            return self.data.contains(entity.toU64());
        }
        
        pub fn remove(self: *Self, entity: Entity) void {
            _ = self.data.remove(entity.toU64());
        }
    };
}

/// World manages entities and components
pub const World = struct {
    allocator: std.mem.Allocator,
    entity_allocator: EntityAllocator,
    
    // Component storage
    transforms: ComponentStorage(components.Transform),
    meshes: ComponentStorage(components.MeshComponent),
    materials: ComponentStorage(components.MaterialComponent),
    dirty_flags: ComponentStorage(components.Dirty),
    
    // Track all alive entities
    entities: std.ArrayList(Entity),
    
    pub fn init(allocator: std.mem.Allocator) !*World {
        const world = try allocator.create(World);
        world.* = World{
            .allocator = allocator,
            .entity_allocator = EntityAllocator.init(allocator),
            .transforms = ComponentStorage(components.Transform).init(allocator),
            .meshes = ComponentStorage(components.MeshComponent).init(allocator),
            .materials = ComponentStorage(components.MaterialComponent).init(allocator),
            .dirty_flags = ComponentStorage(components.Dirty).init(allocator),
            .entities = std.ArrayList(Entity){},
        };
        return world;
    }
    
    pub fn deinit(self: *World) void {
        self.entity_allocator.deinit();
        self.transforms.deinit();
        self.meshes.deinit();
        self.materials.deinit();
        self.dirty_flags.deinit();
        self.entities.deinit(self.allocator);
        self.allocator.destroy(self);
    }
    
    /// Spawn a new entity
    pub fn spawn(self: *World) !Entity {
        const entity = try self.entity_allocator.create();
        try self.entities.append(self.allocator, entity);
        // Mark as dirty by default
        try self.dirty_flags.set(entity, .{ .value = true });
        return entity;
    }
    
    /// Destroy an entity and all its components
    pub fn destroy(self: *World, entity: Entity) !void {
        try self.entity_allocator.destroy(entity);
        self.transforms.remove(entity);
        self.meshes.remove(entity);
        self.materials.remove(entity);
        self.dirty_flags.remove(entity);
        
        // Remove from entities list
        for (self.entities.items, 0..) |e, i| {
            if (e.eql(entity)) {
                _ = self.entities.swapRemove(i);
                break;
            }
        }
    }
    
    /// Set a component on an entity
    pub fn set(self: *World, entity: Entity, comptime component_type: ComponentType, value: anytype) !void {
        switch (component_type) {
            .transform => try self.transforms.set(entity, value),
            .mesh => try self.meshes.set(entity, value),
            .material => try self.materials.set(entity, value),
            .dirty => try self.dirty_flags.set(entity, value),
        }
        // Mark entity as dirty when component changes
        try self.markDirty(entity);
    }
    
    /// Get a component from an entity
    pub fn get(self: *World, entity: Entity, comptime component_type: ComponentType) ?*@TypeOf(switch (component_type) {
        .transform => @as(components.Transform, undefined),
        .mesh => @as(components.MeshComponent, undefined),
        .material => @as(components.MaterialComponent, undefined),
        .dirty => @as(components.Dirty, undefined),
    }) {
        return switch (component_type) {
            .transform => self.transforms.get(entity),
            .mesh => self.meshes.get(entity),
            .material => self.materials.get(entity),
            .dirty => self.dirty_flags.get(entity),
        };
    }
    
    /// Check if entity has a component
    pub fn has(self: *World, entity: Entity, comptime component_type: ComponentType) bool {
        return switch (component_type) {
            .transform => self.transforms.has(entity),
            .mesh => self.meshes.has(entity),
            .material => self.materials.has(entity),
            .dirty => self.dirty_flags.has(entity),
        };
    }
    
    /// Mark an entity as dirty (needs re-batching)
    pub fn markDirty(self: *World, entity: Entity) !void {
        try self.dirty_flags.set(entity, .{ .value = true });
    }
    
    /// Clear dirty flag on an entity
    pub fn clearDirty(self: *World, entity: Entity) !void {
        try self.dirty_flags.set(entity, .{ .value = false });
    }
    
    /// Check if entity is dirty
    pub fn isDirty(self: *World, entity: Entity) bool {
        if (self.dirty_flags.get(entity)) |dirty| {
            return dirty.value;
        }
        return false;
    }
    
    /// Query iterator for entities with specific components
    pub const Query = struct {
        world: *World,
        index: usize,
        required_components: []const ComponentType,
        
        pub const QueryItem = struct {
            entity: Entity,
            transform: ?*components.Transform,
            mesh: ?*components.MeshComponent,
            material: ?*components.MaterialComponent,
        };
        
        pub fn next(self: *Query) ?QueryItem {
            while (self.index < self.world.entities.items.len) {
                const entity = self.world.entities.items[self.index];
                self.index += 1;
                
                // Check if entity has all required components
                var has_all = true;
                inline for (self.required_components) |comp_type| {
                    if (!self.world.has(entity, comp_type)) {
                        has_all = false;
                        break;
                    }
                }
                
                if (has_all) {
                    return QueryItem{
                        .entity = entity,
                        .transform = self.world.transforms.get(entity),
                        .mesh = self.world.meshes.get(entity),
                        .material = self.world.materials.get(entity),
                    };
                }
            }
            return null;
        }
    };
    
    /// Create a query for entities with specific components
    pub fn query(self: *World, required_components: []const ComponentType) Query {
        return Query{
            .world = self,
            .index = 0,
            .required_components = required_components,
        };
    }
};


const std = @import("std");

/// Entity is a unique identifier with generation counter for safe reuse
pub const Entity = packed struct {
    index: u32,
    generation: u32,

    pub fn init(index: u32, generation: u32) Entity {
        return Entity{
            .index = index,
            .generation = generation,
        };
    }

    pub fn toU64(self: Entity) u64 {
        return @as(u64, self.generation) << 32 | @as(u64, self.index);
    }

    pub fn fromU64(value: u64) Entity {
        return Entity{
            .index = @truncate(value & 0xFFFFFFFF),
            .generation = @truncate(value >> 32),
        };
    }

    pub fn eql(self: Entity, other: Entity) bool {
        return self.index == other.index and self.generation == other.generation;
    }
};

/// EntityAllocator manages entity IDs with generation counters
pub const EntityAllocator = struct {
    next_index: u32,
    generations: std.ArrayList(u32),
    free_list: std.ArrayList(u32),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) EntityAllocator {
        return EntityAllocator{
            .next_index = 0,
            .generations = std.ArrayList(u32){},
            .free_list = std.ArrayList(u32){},
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *EntityAllocator) void {
        self.generations.deinit(self.allocator);
        self.free_list.deinit(self.allocator);
    }

    pub fn create(self: *EntityAllocator) !Entity {
        // Reuse free slot if available
        if (self.free_list.items.len > 0) {
            const index = self.free_list.items[self.free_list.items.len - 1];
            _ = self.free_list.pop();
            const generation = self.generations.items[index];
            return Entity.init(index, generation);
        }

        // Allocate new entity
        const index = self.next_index;
        self.next_index += 1;
        try self.generations.append(self.allocator, 0);
        return Entity.init(index, 0);
    }

    pub fn destroy(self: *EntityAllocator, entity: Entity) !void {
        if (entity.index >= self.generations.items.len) return;
        if (self.generations.items[entity.index] != entity.generation) return;

        // Increment generation and add to free list
        self.generations.items[entity.index] += 1;
        try self.free_list.append(self.allocator, entity.index);
    }

    pub fn isAlive(self: *EntityAllocator, entity: Entity) bool {
        if (entity.index >= self.generations.items.len) return false;
        return self.generations.items[entity.index] == entity.generation;
    }
};


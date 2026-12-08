extends RefCounted

var mounts: Dictionary

func _init(locators: Dictionary) -> void:
    mounts = locators

func get_mount(slot: StringName) -> Node3D:
    return mounts.get(slot) as Node3D

func replace_visual(slot: StringName, replacement: Node3D) -> bool:
    var anchor := get_mount(slot)
    if anchor == null or replacement == null or replacement.get_parent() != null:
        return false
    for locator: Node3D in mounts.values():
        if anchor.is_ancestor_of(locator):
            return false
    for previous in anchor.get_children():
        anchor.remove_child(previous)
        previous.queue_free()
    anchor.add_child(replacement)
    return true

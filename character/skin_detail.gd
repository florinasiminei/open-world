extends RefCounted

const CHEEK_PATH := "res://character/player/skin_cheek_measured.png"
const FOREHEAD_PATH := "res://character/player/skin_forehead_measured.png"
static var _measured: Dictionary[String, Texture2D] = {}
static var _mask: Texture2D
static var _textures: Dictionary[String, Texture2D] = {}

static func load_texture(path: String) -> Texture2D:
    if not _textures.has(path):
        var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
        if texture == null:
            var image := Image.load_from_file(ProjectSettings.globalize_path(path))
            if image == null or image.is_empty():
                return null
            image.generate_mipmaps(path.ends_with("_normal.png"))
            texture = ImageTexture.create_from_image(image)
        _textures[path] = texture
    return _textures[path]

static func normal_mask() -> Texture2D:
    if _mask == null:
        var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
        image.fill(Color(0.30, 0.30, 0.30, 0.30))
        _mask = ImageTexture.create_from_image(image)
    return _mask

static func normal_texture(face: bool = true) -> Texture2D:
    var path := CHEEK_PATH if face else FOREHEAD_PATH
    if not _measured.has(path):
        var imported := load(path) as Texture2D
        var image := imported.get_image() if imported != null else null
        if image == null or image.is_empty():
            return null
        image.generate_mipmaps(true)
        _measured[path] = ImageTexture.create_from_image(image)
    return _measured[path]

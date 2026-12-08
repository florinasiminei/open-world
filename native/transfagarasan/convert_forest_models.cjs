// Convert the pinned source GLBs to ordinary GLB geometry and RGBA PNG textures.
// Dependencies: @gltf-transform/core, @gltf-transform/extensions, @gltf-transform/functions, meshoptimizer, sharp, three.
const fs = require("node:fs");
const path = require("node:path");
const { createRequire } = require("node:module");
const { NodeIO } = require("@gltf-transform/core");
const { ALL_EXTENSIONS } = require("@gltf-transform/extensions");
const { dequantize } = require("@gltf-transform/functions");
const { MeshoptDecoder } = require("meshoptimizer");
const sharp = require("sharp");

async function loadBasis() {
    const threeRoot = path.resolve(path.dirname(require.resolve("three")), "..");
    const base = path.join(threeRoot, "examples/jsm/libs/basis");
    const filename = path.join(base, "basis_transcoder.js");
    const source = fs.readFileSync(filename, "utf8");
    const moduleRef = { exports: {} };
    const wrapper = new Function("require", "module", "exports", "__filename", "__dirname", source);
    wrapper(createRequire(filename), moduleRef, moduleRef.exports, filename, base);
    const basis = await moduleRef.exports({ wasmBinary: fs.readFileSync(path.join(base, "basis_transcoder.wasm")) });
    basis.initializeBasis();
    return basis;
}

async function decodeTexture(basis, texture) {
    const file = new basis.KTX2File(texture.getImage());
    try {
        const rgba32 = 13;
        const width = file.getWidth();
        const height = file.getHeight();
        if (!width || !height || !file.startTranscoding()) {
            throw new Error("Cannot initialize Basis texture");
        }
        const rgba = new Uint8Array(file.getImageTranscodedSizeInBytes(0, 0, 0, rgba32));
        if (!file.transcodeImage(rgba, 0, 0, 0, rgba32, 0, -1, -1)) {
            throw new Error("Basis texture decoding failed");
        }
        const png = await sharp(rgba, { raw: { width, height, channels: 4 } }).png().toBuffer();
        texture.setImage(png).setMimeType("image/png");
    } finally {
        file.close();
        file.delete();
    }
}

async function main() {
    const [source, output] = process.argv.slice(2);
    if (!source || !output) throw new Error("Pass the source and output directories.");
    await MeshoptDecoder.ready;
    const basis = await loadBasis();
    const io = new NodeIO().registerExtensions(ALL_EXTENSIONS)
        .registerDependencies({ "meshopt.decoder": MeshoptDecoder });
    fs.mkdirSync(output, { recursive: true });
    for (const name of ["european-beech", "norway-spruce", "silver-birch", "aspen"]) {
        for (const lod of [1, 2]) {
            const filename = name + "-" + lod + ".glb";
            const document = await io.read(path.join(source, filename));
            await document.transform(dequantize());
            for (const texture of document.getRoot().listTextures()) {
                if (texture.getMimeType() === "image/ktx2") await decodeTexture(basis, texture);
            }
            for (const extension of document.getRoot().listExtensionsUsed()) {
                if (["EXT_meshopt_compression", "KHR_texture_basisu"].includes(extension.extensionName)) {
                    extension.dispose();
                }
            }
            await io.write(path.join(output, filename), document);
            process.stdout.write("Converted " + filename + "\n");
        }
    }
}

main().catch(error => {
    process.stderr.write(String(error.stack || error) + "\n");
    process.exitCode = 1;
});

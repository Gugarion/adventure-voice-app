import Foundation
import MLX

// The on-phone picture model, FLUX.2 klein 4B, run with MLX from a 4-bit snapshot saved by mflux:
// a Qwen3 4B text encoder, a 4B rectified-flow transformer and the FLUX.2 VAE.
// The math is adapted from mlx-swift-image by Nordlate Oy (MIT license, see THIRD_PARTY_NOTICES.md),
// with reference pictures added the way FLUX.2 takes them: each picture is encoded by the VAE and joined
// to the picture being drawn, at its own position (time coordinate 10, 20, 30...), so the transformer
// can look at it while it paints.

/// The stored tensors of one part of the model (text_encoder, transformer or vae), by name.
struct KleinTensors {
    let tensors: [String: MLXArray]

    subscript(_ name: String) -> MLXArray {
        guard let t = tensors[name] else { fatalError("Picture model tensor \(name) is missing") }
        return t
    }
    func has(_ name: String) -> Bool { tensors[name] != nil }

    /// Loads every shard listed in `<folder>/model.safetensors.index.json`, and checks the names `required` lists.
    static func load(_ folder: URL, required: [String], onlyRequired: Bool = false) throws -> KleinTensors {
        let indexURL = folder.appendingPathComponent("model.safetensors.index.json")
        guard let index = try? JSONSerialization.jsonObject(with: Data(contentsOf: indexURL)) as? [String: Any],
              let map = index["weight_map"] as? [String: String] else {
            throw PhonePainterError.damaged("\(folder.lastPathComponent) has no readable index")
        }
        var tensors: [String: MLXArray] = [:]
        for shard in Set(map.values).sorted() {
            let arrays = try withError { () throws -> [String: MLXArray] in try loadArrays(url: folder.appendingPathComponent(shard)) }
            tensors.merge(arrays) { a, _ in a }
        }
        // Every tensor the code reads is checked here, so a different snapshot layout gives a readable error, never a crash.
        if let name = required.first(where: { tensors[$0] == nil }) {
            throw PhonePainterError.damaged("\(folder.lastPathComponent) is missing \(name)")
        }
        if onlyRequired {
            // Unused tensors (the text encoder's last layers) are dropped before anything is read from them.
            let keep = Set(required)
            tensors = tensors.filter { keep.contains($0.key) }
        }
        return KleinTensors(tensors: tensors)
    }

    /// Reads the tensors into memory now.
    func materialize() { eval(Array(tensors.values)) }
}

/// `x * sigmoid(x)` (MLXNN's silu, without linking MLXNN).
private func silu(_ x: MLXArray) -> MLXArray { x * sigmoid(x) }

/// The three stored tensors of each 4-bit matrix.
private func kleinMatrices(_ names: [String]) -> [String] {
    names.flatMap { [$0 + ".weight", $0 + ".scales", $0 + ".biases"] }
}

/// 4-bit `quantized_matmul(x, W, scales, biases, transpose: true)` for the matrix stored under `name`.
private func kleinLinear(_ x: MLXArray, _ w: KleinTensors, _ name: String) -> MLXArray {
    quantizedMM(x, w[name + ".weight"], scales: w[name + ".scales"], biases: w[name + ".biases"],
                transpose: true, groupSize: 64, bits: 4)
}

// MARK: - Text encoder (Qwen3 4B)

/// The prompt as the transformer reads it: the outputs of layers 9, 18 and 27, side by side per token.
struct KleinTextEncoder {
    static let selectedLayers = [9, 18, 27]
    static let heads = 32, kvHeads = 8, headDim = 128
    let w: KleinTensors

    static func load(_ folder: URL) throws -> KleinTextEncoder {
        var names = ["embed_tokens.weight", "embed_tokens.scales", "embed_tokens.biases", "rotary_emb.inv_freq"]
        for l in 0..<(selectedLayers.max()!) {
            let p = "layers.\(l)."
            names += ["input_layernorm.weight", "post_attention_layernorm.weight", "self_attn.q_norm.weight", "self_attn.k_norm.weight"].map { p + $0 }
            names += kleinMatrices(["self_attn.q_proj", "self_attn.k_proj", "self_attn.v_proj", "self_attn.o_proj",
                                    "mlp.gate_proj", "mlp.up_proj", "mlp.down_proj"].map { p + $0 })
        }
        return KleinTextEncoder(w: try KleinTensors.load(folder, required: names, onlyRequired: true))
    }

    private static func rmsNorm(_ x: MLXArray, _ weight: MLXArray) -> MLXArray {
        let f = x.asType(.float32)
        let normalized = f * rsqrt(mean(square(f), axis: -1, keepDims: true) + Float(1e-6))
        return (weight.asType(.float32) * normalized).asType(x.dtype)
    }

    private static func rotateHalf(_ x: MLXArray) -> MLXArray {
        let half = x.dim(-1) / 2
        return concatenated([-x[.ellipsis, half...], x[.ellipsis, ..<half]], axis: -1)
    }

    /// `[1, 512, 7680]` bfloat16 prompt embeddings.
    func encode(ids: [Int32], mask: [Int32]) -> MLXArray {
        let seq = ids.count
        let idArray = MLXArray(ids).reshaped(1, seq)
        let maskArray = MLXArray(mask).reshaped(1, seq)
        var h = dequantized(w["embed_tokens.weight"][idArray], scales: w["embed_tokens.scales"][idArray],
                            biases: w["embed_tokens.biases"][idArray], groupSize: 64, bits: 4)
        let dtype = h.dtype

        // Causal mask plus padding, added to the attention scores.
        let negInf = MLXArray(-Float.infinity).asType(dtype)
        let zero = MLXArray(Float(0)).asType(dtype)
        let padding = MLX.where(maskArray .== 1, zero, negInf).reshaped(1, 1, 1, seq)
        let idx = MLXArray(0 ..< Int32(seq))
        let causal = MLX.where(expandedDimensions(idx, axis: 0) .> expandedDimensions(idx, axis: 1), negInf, zero).reshaped(1, 1, seq, seq)
        let additive = (causal + padding).asType(.float32)

        let positions = MLXArray(0 ..< Int32(seq)).asType(.float32).reshaped(1, seq, 1)
        let freqs = positions * w["rotary_emb.inv_freq"].reshaped(1, 1, -1)
        let emb = concatenated([freqs, freqs], axis: -1)
        let cos = expandedDimensions(MLX.cos(emb).asType(dtype), axis: 1)
        let sin = expandedDimensions(MLX.sin(emb).asType(dtype), axis: 1)

        var captured: [Int: MLXArray] = [:]
        let groups = Self.heads / Self.kvHeads
        for layer in 0..<(Self.selectedLayers.max()!) {
            let p = "layers.\(layer)."
            let x = Self.rmsNorm(h, w[p + "input_layernorm.weight"])
            var q = kleinLinear(x, w, p + "self_attn.q_proj").reshaped(1, seq, Self.heads, Self.headDim)
            var k = kleinLinear(x, w, p + "self_attn.k_proj").reshaped(1, seq, Self.kvHeads, Self.headDim)
            var v = kleinLinear(x, w, p + "self_attn.v_proj").reshaped(1, seq, Self.kvHeads, Self.headDim)
            q = Self.rmsNorm(q, w[p + "self_attn.q_norm.weight"]).transposed(0, 2, 1, 3)
            k = Self.rmsNorm(k, w[p + "self_attn.k_norm.weight"]).transposed(0, 2, 1, 3)
            v = v.transposed(0, 2, 1, 3)
            q = q * cos + Self.rotateHalf(q) * sin
            k = k * cos + Self.rotateHalf(k) * sin
            func expand(_ t: MLXArray) -> MLXArray {
                broadcast(expandedDimensions(t, axis: 2), to: [1, Self.kvHeads, groups, seq, Self.headDim])
                    .reshaped(1, Self.heads, seq, Self.headDim)
            }
            let out = MLXFast.scaledDotProductAttention(
                queries: q.asType(.float32), keys: expand(k).asType(.float32), values: expand(v).asType(.float32),
                scale: Float(1.0 / Double(Self.headDim).squareRoot()), mask: MLXFast.ScaledDotProductAttentionMaskMode.array(additive))
            let merged = out.asType(dtype).transposed(0, 2, 1, 3).reshaped(1, seq, Self.heads * Self.headDim)
            h = h + kleinLinear(merged, w, p + "self_attn.o_proj")
            let x2 = Self.rmsNorm(h, w[p + "post_attention_layernorm.weight"])
            let gate = silu(kleinLinear(x2, w, p + "mlp.gate_proj"))
            h = h + kleinLinear(gate * kleinLinear(x2, w, p + "mlp.up_proj"), w, p + "mlp.down_proj")
            if Self.selectedLayers.contains(layer + 1) { captured[layer + 1] = h }
            if layer % 4 == 3 { eval(h) }      // keeps the lazy graph small on a phone
        }
        let stack = stacked(Self.selectedLayers.map { captured[$0]! }, axis: 1)    // [1, 3, S, H]
        return stack.transposed(0, 2, 1, 3).reshaped(1, seq, -1)
    }
}

// MARK: - Latents, positions and schedule

enum KleinLatents {
    /// `(t, h, w, 0)` per token, row by row: `[h * w, 4]` int32.
    static func positions(height: Int, width: Int, t: Int) -> MLXArray {
        let hs = broadcast(expandedDimensions(MLXArray(0 ..< Int32(height)), axis: 1), to: [height, width]).reshaped(-1)
        let ws = broadcast(expandedDimensions(MLXArray(0 ..< Int32(width)), axis: 0), to: [height, width]).reshaped(-1)
        let ts = MLXArray.full(hs.shape, values: MLXArray(Int32(t)), dtype: .int32)
        return stacked([ts, hs, ws, MLXArray.zeros(hs.shape, dtype: .int32)], axis: 1)
    }

    static func textPositions(_ length: Int) -> MLXArray {
        let z = MLXArray.zeros([length], dtype: .int32)
        return stacked([z, z, z, MLXArray(0 ..< Int32(length))], axis: 1)
    }

    /// `[B, C, H, W]` to `[B, 4C, H/2, W/2]`.
    static func patchify(_ x: MLXArray) -> MLXArray {
        let (b, c, h, w) = (x.dim(0), x.dim(1), x.dim(2), x.dim(3))
        return x.reshaped(b, c, h / 2, 2, w / 2, 2).transposed(0, 1, 3, 5, 2, 4).reshaped(b, c * 4, h / 2, w / 2)
    }

    static func unpatchify(_ x: MLXArray) -> MLXArray {
        let (b, c, h, w) = (x.dim(0), x.dim(1), x.dim(2), x.dim(3))
        return x.reshaped(b, c / 4, 2, 2, h, w).transposed(0, 1, 4, 2, 5, 3).reshaped(b, c / 4, h * 2, w * 2)
    }

    /// `[B, C, H, W]` to `[B, H * W, C]`.
    static func pack(_ x: MLXArray) -> MLXArray {
        let (b, c, h, w) = (x.dim(0), x.dim(1), x.dim(2), x.dim(3))
        return x.reshaped(b, c, h * w).transposed(0, 2, 1)
    }

    static func unpack(_ x: MLXArray, height: Int, width: Int) -> MLXArray {
        x.reshaped(x.dim(0), height, width, x.dim(2)).transposed(0, 3, 1, 2)
    }
}

/// The flow-matching Euler schedule FLUX.2 klein was distilled for (shifted by the picture's size).
struct KleinSchedule {
    let sigmas: [Float]       // steps + 1, ending in 0
    var timesteps: [Float] { sigmas.dropLast().map { $0 * 1000 } }

    init(steps: Int, imageTokens: Int) {
        let mu = Self.empiricalMu(imageSeqLen: imageTokens, steps: steps)
        var s: [Float] = []
        for i in 0..<steps {
            let t = 1.0 - Double(i) * (1.0 - 1.0 / Double(steps)) / Double(max(steps - 1, 1))
            let shifted = exp(mu) / (exp(mu) + (1.0 / t - 1.0))
            s.append(Float(shifted))
        }
        sigmas = s + [0]
    }

    static func empiricalMu(imageSeqLen: Int, steps: Int) -> Double {
        let a1 = 8.73809524e-05, b1 = 1.89833333, a2 = 0.00016927, b2 = 0.45666666
        let seq = Double(imageSeqLen)
        if imageSeqLen > 4300 { return a2 * seq + b2 }
        let m200 = a2 * seq + b2, m10 = a1 * seq + b1
        let a = (m200 - m10) / 190.0
        return a * Double(steps) + (m200 - 200.0 * a)
    }
}

// MARK: - Transformer

struct KleinTransformer {
    static let doubleBlocks = 5, singleBlocks = 20, heads = 24, headDim = 128
    static let dim = heads * headDim              // 3072
    let w: KleinTensors

    static func load(_ folder: URL) throws -> KleinTransformer {
        var matrices = ["time_guidance_embed.linear_1", "time_guidance_embed.linear_2", "double_stream_modulation_img.linear",
                        "double_stream_modulation_txt.linear", "single_stream_modulation.linear", "x_embedder", "context_embedder",
                        "norm_out.linear", "proj_out"]
        var norms: [String] = []
        for i in 0..<doubleBlocks {
            let p = "transformer_blocks.\(i)."
            matrices += ["attn.to_q", "attn.to_k", "attn.to_v", "attn.to_out", "attn.add_q_proj", "attn.add_k_proj", "attn.add_v_proj",
                         "attn.to_add_out", "ff.linear_in", "ff.linear_out", "ff_context.linear_in", "ff_context.linear_out"].map { p + $0 }
            norms += ["norm_q", "norm_k", "norm_added_q", "norm_added_k"].map { p + "attn.\($0).weight" }
        }
        for i in 0..<singleBlocks {
            let p = "single_transformer_blocks.\(i).attn."
            matrices += [p + "to_qkv_mlp_proj", p + "to_out"]
            norms += [p + "norm_q.weight", p + "norm_k.weight"]
        }
        let t = KleinTransformer(w: try KleinTensors.load(folder, required: kleinMatrices(matrices) + norms))
        t.w.materialize()
        return t
    }

    private func linear(_ x: MLXArray, _ name: String) -> MLXArray { kleinLinear(x, w, name) }

    private func qkNorm(_ x: MLXArray, _ name: String, castTo dtype: DType? = nil) -> MLXArray {
        MLXFast.rmsNorm(x.asType(.float32), weight: w[name + ".weight"], eps: 1e-5).asType(dtype ?? x.dtype)
    }

    private static func layerNorm(_ x: MLXArray) -> MLXArray { MLXFast.layerNorm(x, eps: 1e-6) }

    private static func swiGLU(_ x: MLXArray) -> MLXArray {
        let halves = x.split(parts: 2, axis: -1)
        return silu(halves[0]) * halves[1]
    }

    private static func timestepFrequencies(_ t: MLXArray) -> MLXArray {
        let half = 128
        let freqs = MLX.exp(Float(-log(10000.0)) * MLXArray(0 ..< Int32(half)).asType(.float32) / Float(half))
        let args = t.asType(.float32)[0..., .newAxis] * freqs[.newAxis]
        return concatenated([MLX.cos(args), MLX.sin(args)], axis: -1)
    }

    /// Per-axis rotary tables (theta 2000, four axes of 32): `[N, 64]` cos and sin.
    static func rotary(_ ids: MLXArray) -> (cos: MLXArray, sin: MLXArray) {
        let pos = ids.asType(.float32)
        var c: [MLXArray] = [], s: [MLXArray] = []
        for axis in 0..<4 {
            let scale = MLXArray((0..<16).map { Float($0 * 2) }) / Float(32)
            let omega = Float(1) / MLX.pow(MLXArray(Float(2000)), scale)
            let out = expandedDimensions(pos[0..., axis], axis: -1) * expandedDimensions(omega, axis: 0)
            c.append(MLX.cos(out)); s.append(MLX.sin(out))
        }
        return (concatenated(c, axis: -1), concatenated(s, axis: -1))
    }

    private static func applyRope(_ q: MLXArray, _ k: MLXArray, cos: MLXArray, sin: MLXArray) -> (MLXArray, MLXArray) {
        let cb = cos.reshaped(1, 1, cos.dim(0), cos.dim(1)), sb = sin.reshaped(1, 1, sin.dim(0), sin.dim(1))
        func mix(_ x: MLXArray) -> MLXArray {
            let pairs = x.asType(.float32).reshaped(Array(x.shape.dropLast()) + [-1, 2])
            let re = pairs[.ellipsis, 0], im = pairs[.ellipsis, 1]
            return stacked([re * cb - im * sb, im * cb + re * sb], axis: -1).reshaped(x.shape).asType(x.dtype)
        }
        return (mix(q), mix(k))
    }

    private static func attention(_ q: MLXArray, _ k: MLXArray, _ v: MLXArray) -> MLXArray {
        let out = MLXFast.scaledDotProductAttention(queries: q, keys: k, values: v,
                                                    scale: Float(1.0 / Double(headDim).squareRoot()),
                                                    mask: MLXFast.ScaledDotProductAttentionMaskMode.none,
                                                    forceFused: true)   // the fused kernel never holds the whole score matrix
        return out.transposed(0, 2, 1, 3).reshaped(q.dim(0), -1, q.dim(1) * q.dim(3))
    }

    private func attnHeads(_ x: MLXArray, _ name: String) -> MLXArray {
        linear(x, name).reshaped(x.dim(0), x.dim(1), Self.heads, Self.headDim).transposed(0, 2, 1, 3)
    }

    private func modulation(_ temb: MLXArray, _ name: String, sets: Int) -> [[MLXArray]] {
        var mod = linear(silu(temb), name + ".linear")
        if mod.ndim == 2 { mod = expandedDimensions(mod, axis: 1) }
        let parts = mod.split(parts: 3 * sets, axis: -1)
        return (0..<sets).map { Array(parts[(3 * $0)..<(3 * $0 + 3)]) }
    }

    private func feedForward(_ x: MLXArray, _ name: String) -> MLXArray {
        linear(Self.swiGLU(linear(x, name + ".linear_in")), name + ".linear_out")
    }

    private func doubleBlock(_ i: Int, hidden: MLXArray, encoder: MLXArray, img: [[MLXArray]], txt: [[MLXArray]],
                             cos: MLXArray, sin: MLXArray) -> (MLXArray, MLXArray) {
        let p = "transformer_blocks.\(i)."
        let a = p + "attn."
        let nh = (1 + img[0][1]) * Self.layerNorm(hidden) + img[0][0]
        let ne = (1 + txt[0][1]) * Self.layerNorm(encoder) + txt[0][0]
        var q = qkNorm(attnHeads(nh, a + "to_q"), a + "norm_q"), k = qkNorm(attnHeads(nh, a + "to_k"), a + "norm_k")
        let v = attnHeads(nh, a + "to_v")
        let eq = qkNorm(attnHeads(ne, a + "add_q_proj"), a + "norm_added_q"), ek = qkNorm(attnHeads(ne, a + "add_k_proj"), a + "norm_added_k")
        let ev = attnHeads(ne, a + "add_v_proj")
        q = concatenated([eq, q], axis: 2); k = concatenated([ek, k], axis: 2)
        let vv = concatenated([ev, v], axis: 2)
        (q, k) = Self.applyRope(q, k, cos: cos, sin: sin)
        let merged = Self.attention(q, k, vv)
        let textLength = encoder.dim(1)
        var h = hidden + img[0][2] * linear(merged[0..., textLength...], a + "to_out")
        var e = encoder + txt[0][2] * linear(merged[0..., ..<textLength], a + "to_add_out")
        h = h + img[1][2] * feedForward((1 + img[1][1]) * Self.layerNorm(h) + img[1][0], p + "ff")
        e = e + txt[1][2] * feedForward((1 + txt[1][1]) * Self.layerNorm(e) + txt[1][0], p + "ff_context")
        return (e, h)
    }

    private func singleBlock(_ i: Int, hidden: MLXArray, mod: [MLXArray], cos: MLXArray, sin: MLXArray) -> MLXArray {
        let p = "single_transformer_blocks.\(i).attn."
        let normed = (1 + mod[1]) * Self.layerNorm(hidden) + mod[0]
        let proj = linear(normed, p + "to_qkv_mlp_proj")
        let top = proj.split(indices: [Self.dim * 3], axis: -1)
        let qkv = top[0].split(parts: 3, axis: -1)
        let (b, s) = (qkv[0].dim(0), qkv[0].dim(1))
        func split(_ x: MLXArray) -> MLXArray { x.reshaped(b, s, Self.heads, Self.headDim).transposed(0, 2, 1, 3) }
        var q = qkNorm(split(qkv[0]), p + "norm_q", castTo: .bfloat16)
        var k = qkNorm(split(qkv[1]), p + "norm_k", castTo: .bfloat16)
        (q, k) = Self.applyRope(q, k, cos: cos, sin: sin)
        let attn = Self.attention(q, k, split(qkv[2]))
        return hidden + mod[2] * linear(concatenated([attn, Self.swiGLU(top[1])], axis: -1), p + "to_out")
    }

    /// Predicts the noise for `latents` (`[1, N, 128]`, the picture being drawn, then any reference pictures).
    func predict(latents: MLXArray, ids: MLXArray, prompt: MLXArray, textIDs: MLXArray, timestep: Float) -> MLXArray {
        let dtype = latents.dtype
        let t = MLXArray([timestep]).asType(dtype)
        let temb = linear(silu(linear(Self.timestepFrequencies(t), "time_guidance_embed.linear_1")),
                          "time_guidance_embed.linear_2").asType(.bfloat16)
        var hidden = linear(latents, "x_embedder")
        var encoder = linear(prompt, "context_embedder")
        let ir = Self.rotary(ids), tr = Self.rotary(textIDs)
        let cos = concatenated([tr.cos, ir.cos], axis: 0), sin = concatenated([tr.sin, ir.sin], axis: 0)
        let img = modulation(temb, "double_stream_modulation_img", sets: 2)
        let txt = modulation(temb, "double_stream_modulation_txt", sets: 2)
        for i in 0..<Self.doubleBlocks {
            (encoder, hidden) = doubleBlock(i, hidden: hidden, encoder: encoder, img: img, txt: txt, cos: cos, sin: sin)
        }
        let textLength = encoder.dim(1)
        hidden = concatenated([encoder, hidden], axis: 1)
        let single = modulation(temb, "single_stream_modulation", sets: 1)[0]
        for i in 0..<Self.singleBlocks {
            hidden = singleBlock(i, hidden: hidden, mod: single, cos: cos, sin: sin)
            if i % 5 == 4 { eval(hidden) }   // keeps the lazy graph small on a phone
        }
        hidden = hidden[0..., textLength...]
        let o = linear(silu(temb).asType(.bfloat16), "norm_out.linear")
        let scale = o[0..., 0 ..< Self.dim], shift = o[0..., Self.dim ..< (2 * Self.dim)]
        hidden = Self.layerNorm(hidden) * expandedDimensions(1 + scale, axis: 1) + expandedDimensions(shift, axis: 1)
        return linear(hidden, "proj_out")
    }
}

// MARK: - VAE

struct KleinVAE {
    let w: KleinTensors

    static func load(_ folder: URL) throws -> KleinVAE {
        var names = ["bn.running_mean", "bn.running_var"]
        func norm(_ n: String) { names += [n + ".weight", n + ".bias"] }
        func conv(_ n: String) { names += [n + ".weight", n + ".bias"] }
        func resnet(_ n: String) { norm(n + ".norm1"); conv(n + ".conv1"); norm(n + ".norm2"); conv(n + ".conv2") }
        for side in ["encoder", "decoder"] {
            let mid = side + ".mid_block"
            resnet(mid + ".resnets.0"); resnet(mid + ".resnets.1"); norm(mid + ".attentions.0.group_norm")
            for m in ["to_q", "to_k", "to_v", "to_out"] { names += kleinMatrices([mid + ".attentions.0." + m]) + [mid + ".attentions.0." + m + ".bias"] }
        }
        conv("encoder.conv_in"); norm("encoder.conv_norm_out"); conv("encoder.conv_out")
        for i in 0..<4 {
            for j in 0..<2 { resnet("encoder.down_blocks.\(i).resnets.\(j)") }
            if i < 3 { conv("encoder.down_blocks.\(i).downsamplers.0.conv") }
        }
        conv("decoder.conv_in"); norm("decoder.conv_norm_out"); conv("decoder.conv_out")
        for i in 0..<4 {
            for j in 0..<3 { resnet("decoder.up_blocks.\(i).resnets.\(j)") }
            if i < 3 { conv("decoder.up_blocks.\(i).upsamplers.0.conv") }
        }
        conv("quant_conv"); conv("post_quant_conv")
        let v = KleinVAE(w: try KleinTensors.load(folder, required: names))
        v.w.materialize()
        return v
    }

    private func conv(_ x: MLXArray, _ name: String, padding: Int = 1) -> MLXArray {
        conv2d(x, w[name + ".weight"], padding: IntOrPair(padding)) + w[name + ".bias"]
    }

    /// Group norm in float32, cast after the affine step.
    private func norm(_ x: MLXArray, _ name: String) -> MLXArray {
        let (b, h, wd, c) = (x.dim(0), x.dim(1), x.dim(2), x.dim(3)), g = 32
        var y = x.asType(.float32).reshaped(b, -1, g, c / g).transposed(0, 2, 1, 3).reshaped(b, g, -1)
        y = MLXFast.layerNorm(y, weight: nil, bias: nil, eps: 1e-6)
        y = y.reshaped(b, g, -1, c / g).transposed(0, 2, 1, 3).reshaped(b, h, wd, c)
        return (w[name + ".weight"] * y + w[name + ".bias"]).asType(.bfloat16)
    }

    private func linear(_ x: MLXArray, _ name: String) -> MLXArray { kleinLinear(x, w, name) + w[name + ".bias"] }

    private func resnet(_ x: MLXArray, _ n: String) -> MLXArray {
        var h = conv(silu(norm(x, n + ".norm1")), n + ".conv1")
        h = conv(silu(norm(h, n + ".norm2")), n + ".conv2")
        return h + (w.has(n + ".conv_shortcut.weight") ? conv(x, n + ".conv_shortcut", padding: 0) : x)
    }

    private func attention(_ x: MLXArray, _ n: String) -> MLXArray {
        let (b, h, wd, c) = (x.dim(0), x.dim(1), x.dim(2), x.dim(3))
        let normed = norm(x, n + ".group_norm")
        func project(_ p: String) -> MLXArray { linear(normed, n + "." + p).reshaped(b, h * wd, 1, c).transposed(0, 2, 1, 3) }
        let y = MLXFast.scaledDotProductAttention(queries: project("to_q"), keys: project("to_k"), values: project("to_v"),
                                                  scale: Float(1.0 / Double(c).squareRoot()), mask: MLXFast.ScaledDotProductAttentionMaskMode.none)
        return x + linear(y.transposed(0, 2, 1, 3).reshaped(b, h, wd, c), n + ".to_out")
    }

    private var bnMean: MLXArray { w["bn.running_mean"].reshaped(1, 128, 1, 1) }
    private var bnStd: MLXArray { MLX.sqrt(w["bn.running_var"].reshaped(1, 128, 1, 1) + Float(1e-4)) }

    /// A reference picture (`[1, 3, H, W]` float32 in -1...1, sides multiples of 16) as packed tokens `[1, (H/16)(W/16), 128]`.
    func encodeReference(_ image: MLXArray) -> MLXArray {
        var h = conv(image.transposed(0, 2, 3, 1), "encoder.conv_in")
        for i in 0..<4 {
            for j in 0..<2 { h = resnet(h, "encoder.down_blocks.\(i).resnets.\(j)") }
            if i < 3 {
                let n = "encoder.down_blocks.\(i).downsamplers.0.conv"
                let p = padded(h, widths: [.init(0), .init((0, 1)), .init((0, 1)), .init(0)])
                h = conv2d(p, w[n + ".weight"], stride: 2, padding: 0) + w[n + ".bias"]
            }
            eval(h)
        }
        h = resnet(h, "encoder.mid_block.resnets.0")
        h = attention(h, "encoder.mid_block.attentions.0")
        h = resnet(h, "encoder.mid_block.resnets.1")
        h = conv(silu(norm(h, "encoder.conv_norm_out")).asType(.bfloat16), "encoder.conv_out")
        h = conv(h, "quant_conv", padding: 0)
        let mean = h.transposed(0, 3, 1, 2)[0..., 0 ..< 32, 0..., 0...]      // [1, 32, H/8, W/8]
        let patched = KleinLatents.patchify(mean)
        let normalized = (patched - bnMean.asType(patched.dtype)) / bnStd.asType(patched.dtype)
        return KleinLatents.pack(normalized)
    }

    /// Packed latents `[1, 128, H/16, W/16]` to pixels `[1, 3, H, W]` in -1...1.
    func decode(_ packed: MLXArray) -> MLXArray {
        let x = KleinLatents.unpatchify(packed * bnStd + bnMean)
        var h = conv(x.transposed(0, 2, 3, 1), "post_quant_conv", padding: 0)
        h = conv(h, "decoder.conv_in")
        h = resnet(h, "decoder.mid_block.resnets.0")
        h = attention(h, "decoder.mid_block.attentions.0")
        h = resnet(h, "decoder.mid_block.resnets.1")
        eval(h)
        for i in 0..<4 {
            for j in 0..<3 { h = resnet(h, "decoder.up_blocks.\(i).resnets.\(j)") }
            if i < 3 {
                let (b, y, xx, c) = (h.dim(0), h.dim(1), h.dim(2), h.dim(3))
                h = broadcast(h[0..., 0..., .newAxis, 0..., .newAxis, 0...], to: [b, y, 2, xx, 2, c]).reshaped(b, y * 2, xx * 2, c)
                h = conv(h, "decoder.up_blocks.\(i).upsamplers.0.conv")
            }
            eval(h)
        }
        h = conv(silu(norm(h, "decoder.conv_norm_out")).asType(.bfloat16), "decoder.conv_out")
        return h.transposed(0, 3, 1, 2)
    }
}

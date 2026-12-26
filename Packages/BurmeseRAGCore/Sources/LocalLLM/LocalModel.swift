import Foundation
import llama

public struct LocalModelError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
}

/// Runs a Gemma 4 GGUF file with llama.cpp. One question at a time; nothing is kept between questions.
public actor LocalModel {
    private let model: OpaquePointer
    private let context: OpaquePointer
    private let contextSize = 6144
    private let batchSize = 512

    private static let backend: Void = llama_backend_init()

    public init(path: String, useGPU: Bool = true) throws {
        _ = Self.backend
        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = useGPU ? -1 : 0
        modelParams.load_mode = LLAMA_LOAD_MODE_MMAP // file-backed pages do not count against the app's memory limit
        guard let model = llama_model_load_from_file(path, modelParams) else {
            throw LocalModelError(message: "Could not load the model. Delete it and download it again.")
        }
        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(contextSize)
        contextParams.n_batch = UInt32(batchSize)
        let threads = Int32(max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2)))
        contextParams.n_threads = threads
        contextParams.n_threads_batch = threads
        guard let context = llama_init_from_model(model, contextParams) else {
            llama_model_free(model)
            throw LocalModelError(message: "Not enough memory to run the model. Close other apps and try again.")
        }
        self.model = model
        self.context = context
    }

    deinit {
        llama_free(context)
        llama_model_free(model)
    }

    /// Gemma 4's chat format, as rendered by its own chat template with thinking off.
    static func format(system: String, user: String) -> String {
        "<|turn>system\n\(system)<turn|>\n<|turn>user\n\(user)<turn|>\n<|turn>model\n"
    }

    private func tokenize(_ text: String) -> [llama_token] {
        let vocab = llama_model_get_vocab(model)
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 8)
        // add_special adds <bos>; parse_special turns the turn markers into control tokens.
        let count = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), true, true)
        return count > 0 ? Array(tokens.prefix(Int(count))) : []
    }

    /// Whether the prompt leaves room for an answer of `maxTokens`.
    public func fits(system: String, user: String, maxTokens: Int = 768) -> Bool {
        tokenize(Self.format(system: system, user: user)).count + maxTokens <= contextSize
    }

    public func generate(system: String, user: String, maxTokens: Int = 768,
                         onText: @Sendable (String) -> Void = { _ in }) throws -> String {
        // Document text must not be able to fake a turn marker.
        let clean = { (text: String) in
            text.replacingOccurrences(of: "<|turn>", with: "").replacingOccurrences(of: "<turn|>", with: "")
        }
        let prompt = tokenize(Self.format(system: clean(system), user: clean(user)))
        guard !prompt.isEmpty, prompt.count + maxTokens <= contextSize else {
            throw LocalModelError(message: "The question and passages are too long for the offline model.")
        }

        llama_memory_clear(llama_get_memory(context), true)
        guard let batch = llama_batch_ext_init(context) else { throw LocalModelError(message: "Could not start the model.") }
        defer { llama_batch_ext_free(batch) }
        let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())!
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.2))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(42))

        var position: llama_pos = 0
        func decode(_ tokens: ArraySlice<llama_token>) throws {
            llama_batch_ext_clear(batch)
            var last: Int32 = 0
            for token in tokens {
                last = llama_batch_ext_add_token(batch, 0, token)
                var pos = position
                _ = llama_batch_ext_set_pos(batch, last, &pos)
                position += 1
            }
            _ = llama_batch_ext_set_output_logits(batch, last, true)
            guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw LocalModelError(message: "The model stopped unexpectedly. Try again.")
            }
        }

        for start in stride(from: 0, to: prompt.count, by: batchSize) {
            try Task.checkCancellation()
            try decode(prompt[start..<min(start + batchSize, prompt.count)])
        }

        let vocab = llama_model_get_vocab(model)
        var bytes: [UInt8] = []
        var buffer = [CChar](repeating: 0, count: 256)
        for _ in 0..<maxTokens {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            let written = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
            if written > 0 {
                bytes.append(contentsOf: buffer.prefix(Int(written)).map { UInt8(bitPattern: $0) })
                // A Burmese letter can be split across two tokens; only publish complete text.
                if let text = String(bytes: bytes, encoding: .utf8) { onText(text) }
            }
            try decode([token][...])
        }
        let answer = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw LocalModelError(message: "The model returned an empty answer.") }
        return answer
    }
}

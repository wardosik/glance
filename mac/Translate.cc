// C boundary for the two C++ libraries. Called only from the translation queue.
#include <ctranslate2/translator.h>
#include <sentencepiece_processor.h>
#include <string>
#include <memory>
#include <list>
#include <algorithm>

namespace {
struct Engine {
    sentencepiece::SentencePieceProcessor source, target;
    ctranslate2::Translator model;
    explicit Engine(const std::string &directory)
        : model(directory, ctranslate2::Device::CPU, ctranslate2::ComputeType::INT8,
                {0}, false, ctranslate2::ReplicaPoolConfig{4}) {
        if (!source.Load(directory + "/source.spm").ok() || !target.Load(directory + "/target.spm").ok())
            throw std::runtime_error("Tokenizer unavailable");
    }
    std::string translate(const char *text, const char *prefix) {
        auto tokens = source.EncodeAsPieces(text);
        if (prefix && *prefix) tokens.insert(tokens.begin(), prefix);
        tokens.emplace_back("</s>");
        ctranslate2::TranslationOptions options;
        options.beam_size = 4;
        options.max_decoding_length = std::min<size_t>(192, tokens.size() * 3 + 12);
        options.no_repeat_ngram_size = 4;
        auto results = model.translate_batch({tokens},options);
        return target.DecodePieces(results.at(0).hypotheses.at(0));
    }
};
std::list<std::pair<std::string, std::unique_ptr<Engine>>> engines;
}

extern "C" void gl_release_models() noexcept {
    engines.clear();
}

extern "C" const char *gl_translate(const char *dir, const char *text, const char *prefix) noexcept {
    try {
        // Two pivot legs plus the alternate input in Auto mode. All calls
        // are serialized on the translation queue.
        auto it = std::find_if(engines.begin(), engines.end(), [dir](const auto &p) { return p.first == dir; });
        if (it == engines.end()) {
            if (engines.size() == 3) engines.pop_back();
            engines.emplace_front(dir, std::make_unique<Engine>(dir));
        } else {
            engines.splice(engines.begin(), engines, it);
        }
        static std::string output;
        output = engines.front().second->translate(text, prefix);
        return output.c_str();
    } catch (...) {
        return nullptr;
    }
}

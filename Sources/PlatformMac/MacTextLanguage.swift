import NaturalLanguage
import AudiobookCore

/// The Mac's language teller: the system's recogniser.
package struct MacTextLanguage: TextLanguage {
    package init() {}

    package func confidence(that text: String, is code: String) -> Double {
        let recogniser = NLLanguageRecognizer()
        recogniser.processString(text)
        // The recogniser can name a variant ("zh-Hant" for "zh").
        return recogniser.languageHypotheses(withMaximum: 5).first { $0.key.rawValue.hasPrefix(code) }?.value ?? 0
    }
}

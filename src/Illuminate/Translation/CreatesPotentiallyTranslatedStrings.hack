namespace Illuminate\Translation;

use namespace HH\Lib\{C, Vec};

// Laravel's Illuminate\Translation\CreatesPotentiallyTranslatedStrings.
// Laravel's pending string records its message in a destructor, after the
// rule had the chance to translate it. HHVM does not run destructors, so
// the strings are kept here and read when the rule's messages are
// collected, which is also after the rule has translated them.
trait CreatesPotentiallyTranslatedStrings {
    // The validator that supplies the translator.
    protected ?\Illuminate\Validation\Validator $validator = null;

    // The pending strings with the attribute they belong to, or null for
    // the attribute under validation.
    private vec<(?string, PotentiallyTranslatedString)> $pendingStrings = vec[];

    // Create a pending potentially translated string.
    protected function pendingPotentiallyTranslatedString(
        string $attribute,
        ?string $message,
    ): PotentiallyTranslatedString {
        $validator = $this->validator;
        invariant(
            $validator is nonnull,
            'The rule needs a validator to translate its messages.',
        );
        $string = new PotentiallyTranslatedString(
            $message ?? $attribute,
            $validator->getTranslator(),
        );
        $this->pendingStrings[] =
            tuple($message is null ? null : $attribute, $string);
        return $string;
    }

    // Forget the strings of an earlier run.
    protected function forgetPendingStrings(): void {
        $this->pendingStrings = vec[];
    }

    // The messages so far: a list when every message is for the attribute
    // under validation, otherwise messages keyed by attribute, with list
    // keys for the others, as Laravel's $this->messages array holds them.
    protected function pendingMessages(
    ): \Illuminate\Contracts\Validation\RuleMessage {
        if (C\every($this->pendingStrings, $pending ==> $pending[0] is null))
            return Vec\map(
                $this->pendingStrings,
                $pending ==> $pending[1]->toString(),
            );
        $messages = dict[];
        $next = 0;
        foreach ($this->pendingStrings as list($key, $string)) {
            if ($key is null) {
                $messages[$next] = $string->toString();
                $next++;
            } else {
                $messages[$key] = $string->toString();
            }
        }
        return $messages;
    }
}

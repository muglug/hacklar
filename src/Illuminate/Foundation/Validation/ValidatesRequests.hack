namespace Illuminate\Foundation\Validation;

use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\Request;
use type Illuminate\Validation\{RuleSet, ValidationException, Validator};

/**
 * Laravel's ValidatesRequests trait for controllers. Rules are the typed
 * rule sets the Validator takes, and the validator is built directly,
 * where Laravel resolves the validation factory. A precognitive request
 * validates only the fields it names, as Validator::setPrecognitiveFields
 * does. validateWith() takes the request explicitly, as Hack has no
 * request() helper.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait ValidatesRequests {
    // Run the validation routine against the given validator.
    public function validateWith(
        Validator $validator,
        Request $request,
    ): dict<arraykey, mixed> {
        if ($request->isPrecognitive())
            $validator->after(Precognition::afterValidationHook($request))
                ->setPrecognitiveFields($request->precognitiveFields());

        $validator->check();
        return $validator->validated();
    }

    // Validate the given request with the given rules.
    public function validate(
        Request $request,
        dict<string, RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        $validator = new Validator(
            null,
            $request->all(),
            $rules,
            $messages,
            $attributes,
        );

        return $this->validateWith($validator, $request);
    }

    // Validate the given request with the given rules, under an error bag.
    public function validateWithBag(
        string $errorBag,
        Request $request,
        dict<string, RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        try {
            return $this->validate($request, $rules, $messages, $attributes);
        } catch (ValidationException $e) {
            $e->errorBag = $errorBag;
            throw $e;
        }
    }
}

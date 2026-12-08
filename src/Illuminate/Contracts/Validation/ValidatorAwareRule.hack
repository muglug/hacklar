namespace Illuminate\Contracts\Validation;

use type Illuminate\Validation\Validator;

// Laravel's Illuminate\Contracts\Validation\ValidatorAwareRule.
interface ValidatorAwareRule {
    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setValidator(Validator $validator): this;
}

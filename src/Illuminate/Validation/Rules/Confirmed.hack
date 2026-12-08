namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\Confirmed.
final class Confirmed
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The optional parameter.
    protected ?string $confirmationField = null;

    // Set the parameter.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function customField(string $confirmationField): this {
        $this->confirmationField = $confirmationField;

        return $this;
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        $confirmationField = $this->confirmationField;
        return $confirmationField is null
            ? vec['confirmed']
            : vec['confirmed', $confirmationField];
    }
}

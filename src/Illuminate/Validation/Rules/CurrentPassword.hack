namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\CurrentPassword.
final class CurrentPassword
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The optional parameter.
    protected ?string $guard = null;

    // Set the parameter.
    public function guard(string $guard): this {
        $this->guard = $guard;

        return $this;
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        $guard = $this->guard;
        return $guard is null
            ? vec['current_password']
            : vec['current_password', $guard];
    }
}

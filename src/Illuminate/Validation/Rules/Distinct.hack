namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;

// Laravel's Illuminate\Validation\Rules\Distinct.
final class Distinct
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The distinct options.
    protected vec<string> $options = vec[];

    // Compare values strictly.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function strict(): this {
        $this->options[] = 'strict';

        return $this;
    }

    // Compare values without case.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ignoreCase(): this {
        $this->options[] = 'ignore_case';

        return $this;
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(vec['distinct'], Vec\unique($this->options));
    }
}

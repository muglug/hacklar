namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;

// Laravel's Illuminate\Validation\Rules\Timezone.
final class Timezone
    implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // Create a new timezone rule instance.
    public function __construct(protected ?vec<string> $arguments = null) {}

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(vec['timezone'], $this->arguments ?? vec[]);
    }
}

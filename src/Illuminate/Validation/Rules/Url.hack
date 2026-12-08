namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Vec;

// Laravel's Illuminate\Validation\Rules\Url.
final class Url implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The allowed protocols.
    protected ?vec<string> $protocols = null;

    // Set the allowed protocols.
    public function protocols(vec<string> $protocols): this {
        $this->protocols = $protocols;

        return $this;
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return Vec\concat(vec['url'], $this->protocols ?? vec[]);
    }
}

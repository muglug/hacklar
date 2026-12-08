namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\Uuid.
final class Uuid implements \Illuminate\Contracts\Validation\ParameterizedRule {
    use Concerns\FormatsParameters;

    // The UUID version.
    protected ?arraykey $version = null;

    // Set the UUID version, such as 4 or "max".
    public function version(arraykey $version): this {
        $this->version = $version;

        return $this;
    }

    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        $version = $this->version;
        return $version is null ? vec['uuid'] : vec['uuid', (string)$version];
    }
}

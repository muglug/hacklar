namespace Illuminate\Validation\Rules;

use namespace HH\Lib\C;

// Laravel's Illuminate\Validation\Rules\IpAddress.
final class IpAddress implements \HackCompat\Validation\StringableRule {
    // The IP version, or null for either.
    protected ?int $version = null;

    // The allowed IP versions.
    private vec<int> $allowedVersions = vec[4, 6];

    // Only allow the given IP version.
    public function version(int $version): this {
        if (!C\contains($this->allowedVersions, $version))
            throw new \InvalidArgumentException(\HH\Lib\Str\format(
                'The provided IP version %d is invalid. Please use one of these: %s',
                $version,
                \HH\Lib\Str\join(
                    \HH\Lib\Vec\map($this->allowedVersions, $v ==> (string)$v),
                    ', ',
                ),
            ));

        $this->version = $version;

        return $this;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        $version = $this->version;
        return $version is null ? 'ip' : 'ipv'.(string)$version;
    }
}

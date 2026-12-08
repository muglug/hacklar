namespace HackCompat\Mime\Header;

use namespace HH\Lib\{Regex, Str};

// A header value followed by ; name=value parameters, as Content-Type.
final class ParameterizedHeader extends AbstractHeader {
    public function __construct(
        string $name,
        private string $value,
        private dict<string, string> $parameters = dict[],
    ) {
        parent::__construct($name);
    }

    public function getValue(): string {
        return $this->value;
    }

    public function getParameter(string $name): ?string {
        return $this->parameters[$name] ?? null;
    }

    <<__Override>>
    public function getBodyAsString(): string {
        $body = $this->value;
        foreach ($this->parameters as $name => $value)
            $body .= '; '.self::parameter($name, $value);
        return $body;
    }

    <<__Override>>
    public function toString(): string {
        return $this->getName().': '.$this->getBodyAsString();
    }

    private static function parameter(string $name, string $value): string {
        if (!Regex\matches($value, re'/^[\x20-\x7e]*$/D'))
            return $name."*=utf-8''".\rawurlencode($value);
        if (Regex\matches($value, re'/^[A-Za-z0-9!#$%&\'*+.^_`|~-]+$/D'))
            return $name.'='.$value;
        return $name.
            '="'.
            Str\replace_every($value, dict['\\' => '\\\\', '"' => '\\"']).
            '"';
    }
}

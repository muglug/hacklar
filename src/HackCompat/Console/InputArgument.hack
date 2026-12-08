namespace HackCompat\Console;

// The default of an argument or option: none, one value or an array's.
case type InputDefault = string | vec<string>;

/**
 * Symfony's InputArgument, as far as Illuminate\Console\Parser builds it:
 * a positional argument's name, mode, description and default. Symfony's
 * console is not ported; Command::registerSignature() turns parsed
 * arguments into this project's console registration.
 */
final class InputArgument {
    const int REQUIRED = 1;
    const int OPTIONAL = 2;
    const int IS_ARRAY = 4;

    public function __construct(
        private string $name,
        private int $mode = self::OPTIONAL,
        private string $description = '',
        private ?InputDefault $default = null,
    ) {}

    public function getName(): string {
        return $this->name;
    }

    public function isRequired(): bool {
        return ($this->mode & self::REQUIRED) === self::REQUIRED;
    }

    public function isArray(): bool {
        return ($this->mode & self::IS_ARRAY) === self::IS_ARRAY;
    }

    public function getDescription(): string {
        return $this->description;
    }

    public function getDefault(): ?InputDefault {
        return $this->default;
    }
}

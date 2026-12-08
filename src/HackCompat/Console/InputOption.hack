namespace HackCompat\Console;

/**
 * Symfony's InputOption, as far as Illuminate\Console\Parser builds it:
 * an option's name, shortcut, mode, description and default.
 */
final class InputOption {
    const int VALUE_NONE = 1;
    const int VALUE_REQUIRED = 2;
    const int VALUE_OPTIONAL = 4;
    const int VALUE_IS_ARRAY = 8;

    public function __construct(
        private string $name,
        private ?string $shortcut = null,
        private int $mode = self::VALUE_NONE,
        private string $description = '',
        private ?InputDefault $default = null,
    ) {}

    public function getName(): string {
        return $this->name;
    }

    public function getShortcut(): ?string {
        return $this->shortcut;
    }

    public function acceptValue(): bool {
        return
            ($this->mode & (self::VALUE_REQUIRED | self::VALUE_OPTIONAL)) !== 0;
    }

    public function isArray(): bool {
        return ($this->mode & self::VALUE_IS_ARRAY) === self::VALUE_IS_ARRAY;
    }

    public function getDescription(): string {
        return $this->description;
    }

    public function getDefault(): ?InputDefault {
        return $this->default;
    }
}

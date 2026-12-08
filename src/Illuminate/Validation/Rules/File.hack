namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Contracts\Validation\{
    DataAwareRule,
    Rule,
    RuleMessage,
    ValidatorAwareRule,
};
use type Illuminate\Validation\{RuleSet, Validator};

// A file size: kilobytes, or a string such as "1024kb", "10mb", "2gb" or
// "1tb".
case type FileSize = int | string;

// MIME types or file extensions: one, or a list.
case type FileTypes = string | vec<string>;

// The default file rule: an instance, or a callback making one.
case type FileDefault = File | (function(): File);

// Laravel's Illuminate\Validation\Rules\File, made by Rule::file(). The
// default is a File instance or a callback returning one, so Laravel's
// "callable or instance" argument check is the type. Macros are not ported.
// The underlying validator is constructed directly in place of the
// Validator facade.
<<__ConsistentConstruct>>
/* HAKANA_IGNORE[MissingFinalOrAbstract] Extended by ImageFile, as in Laravel. */
class File implements Rule, DataAwareRule, ValidatorAwareRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The MIME types that the given file should match. This list may also
    // contain file extensions.
    protected vec<string> $allowedMimetypes = vec[];

    // The extensions that the given file should match.
    protected vec<string> $allowedExtensions = vec[];

    // The minimum size in kilobytes that the file can be.
    protected ?int $minimumFileSize = null;

    // The maximum size in kilobytes that the file can be.
    protected ?int $maximumFileSize = null;

    // The required file encoding.
    protected ?string $encoding = null;

    // Custom rules that will be merged into the validation rules.
    protected vec<\Hacklar\Rule> $customRules = vec[];

    // The error messages after validation, if any.
    protected vec<string> $messages = vec[];

    // The data under validation.
    protected dict<arraykey, mixed> $data = dict[];

    // The validator performing the validation.
    protected ?Validator $validator = null;

    // The callback that will generate the "default" version of the file
    // rule.
    public static ?FileDefault $defaultCallback = null;

    public function __construct() {}

    // Set the default callback to be used for determining the file default
    // rules. If no argument is passed, the default file rule configuration
    // is returned.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    <<__NeedsConcrete>>
    public static function defaults(?FileDefault $callback = null): ?File {
        if ($callback is null) {
            return static::default();
        }

        File::$defaultCallback = $callback;

        return null;
    }

    // Get the default configuration of the file rule.
    <<__NeedsConcrete>>
    public static function default(): File {
        $callback = File::$defaultCallback;
        if ($callback is File) return $callback;
        if ($callback is nonnull) return $callback();

        return new static();
    }

    // Limit the uploaded file to only image types.
    public static function image(bool $allowSvg = false): ImageFile {
        return new ImageFile($allowSvg);
    }

    // Limit the uploaded file to the given MIME types or file extensions.
    <<__NeedsConcrete>>
    public static function types(FileTypes $mimetypes): this {
        $file = new static();
        $file->allowedMimetypes =
            $mimetypes is string ? vec[$mimetypes] : $mimetypes;

        return $file;
    }

    // Limit the uploaded file to the given file extensions.
    public function extensions(FileTypes $extensions): this {
        $this->allowedExtensions =
            $extensions is string ? vec[$extensions] : $extensions;

        return $this;
    }

    // Indicate that the uploaded file should be exactly a certain size in
    // kilobytes.
    public function size(FileSize $size): this {
        $this->minimumFileSize = $this->toKilobytes($size);
        $this->maximumFileSize = $this->minimumFileSize;

        return $this;
    }

    // Indicate that the uploaded file should be between a minimum and
    // maximum size in kilobytes.
    public function between(FileSize $minSize, FileSize $maxSize): this {
        $this->minimumFileSize = $this->toKilobytes($minSize);
        $this->maximumFileSize = $this->toKilobytes($maxSize);

        return $this;
    }

    // Indicate that the uploaded file should be no less than the given
    // number of kilobytes.
    public function min(FileSize $size): this {
        $this->minimumFileSize = $this->toKilobytes($size);

        return $this;
    }

    // Indicate that the uploaded file should be no more than the given
    // number of kilobytes.
    public function max(FileSize $size): this {
        $this->maximumFileSize = $this->toKilobytes($size);

        return $this;
    }

    // Indicate that the uploaded file should be in the given encoding.
    public function encoding(string $encoding): this {
        $this->encoding = $encoding;

        return $this;
    }

    // Convert a potentially human-friendly file size to kilobytes.
    protected function toKilobytes(FileSize $size): int {
        if ($size is int) {
            return $size;
        }

        $size = Str\lowercase(Str\trim($size));
        $multipliers = dict[
            'kb' => 1.0,
            'mb' => 1000.0,
            'gb' => 1000000.0,
            'tb' => 1000000000.0,
        ];
        $suffix = Str\slice($size, Str\length($size) - 2);
        $multiplier = $multipliers[$suffix] ?? null;
        if (Str\length($size) < 2 || $multiplier is null) {
            throw new \InvalidArgumentException('Invalid file size suffix.');
        }
        $number = Str\trim(Str\slice($size, 0, Str\length($size) - 2));
        $value = \is_numeric($number) ? (float)$number : 0.0;

        return (int)Math\round($value * $multiplier);
    }

    // Specify additional validation rules that should be merged with the
    // default rules during validation.
    public function rules(RuleSet $rules): this {
        $this->customRules = Vec\concat(
            $this->customRules,
            $rules is vec<_> ? $rules : vec[$rules],
        );

        return $this;
    }

    // Determine if the validation rule passes.
    public function passes(string $attribute, mixed $value): bool {
        $this->messages = vec[];
        $outer = $this->validator;

        $validator = new Validator(
            $outer?->getTranslator(),
            $this->data,
            dict[$attribute => $this->buildValidationRules()],
            $outer?->customMessages ?? dict[],
            $outer?->customAttributes ?? dict[],
        );

        if ($validator->fails()) {
            return $this->fail($validator->messages()->all());
        }

        return true;
    }

    // Build the list of underlying validation rules based on the current
    // state.
    protected function buildValidationRules(): vec<\Hacklar\Rule> {
        $rules = Vec\concat(vec['file'], $this->buildMimetypes());

        if (!C\is_empty($this->allowedExtensions)) {
            $rules[] = 'extensions:'.
                Str\join(
                    Vec\map($this->allowedExtensions, $e ==> Str\lowercase($e)),
                    ',',
                );
        }

        $min = $this->minimumFileSize;
        $max = $this->maximumFileSize;
        if ($min is null) {
            if ($max is nonnull) $rules[] = 'max:'.$max;
        } else if ($max is null) {
            $rules[] = 'min:'.$min;
        } else {
            $rules[] = $min !== $max ? 'between:'.$min.','.$max : 'size:'.$min;
        }

        if ($this->encoding is nonnull && $this->encoding !== '') {
            $rules[] = 'encoding:'.$this->encoding;
        }

        return Vec\concat($rules, $this->customRules);
    }

    // Separate the given MIME types from extensions and return the rules to
    // validate against.
    protected function buildMimetypes(): vec<\Hacklar\Rule> {
        if (C\is_empty($this->allowedMimetypes)) {
            return vec[];
        }

        $rules = vec[];
        $mimetypes = Vec\filter(
            $this->allowedMimetypes,
            $type ==> Str\contains($type, '/'),
        );
        $mimes = Vec\filter(
            $this->allowedMimetypes,
            $type ==> !C\contains($mimetypes, $type),
        );

        if (!C\is_empty($mimetypes)) {
            $rules[] = 'mimetypes:'.Str\join($mimetypes, ',');
        }

        if (!C\is_empty($mimes)) {
            $rules[] = 'mimes:'.Str\join($mimes, ',');
        }

        return $rules;
    }

    // Adds the given failures, and return false.
    protected function fail(vec<string> $messages): bool {
        $this->messages = Vec\concat($this->messages, $messages);

        return false;
    }

    // Get the validation error message.
    public function message(): RuleMessage {
        return $this->messages;
    }

    // Set the current validator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }

    // Set the current data under validation.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;

        return $this;
    }
}

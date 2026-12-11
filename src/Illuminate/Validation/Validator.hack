namespace Illuminate\Validation;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Contracts\Translation\Translator;
use type Illuminate\Support\ValidatedInput;
use type Illuminate\Translation\{
    ArrayLoader,
    FileLoader,
    Translator as DefaultTranslator,
};
use type Hacklar\{DataPath, PrecognitiveFields, ValidationSelection};

type AfterValidationCallback = (function(Validator): void);
type ValidatorExtension = (function(
    string,
    mixed,
    vec<string>,
    Validator,
): bool);
type ValidatorReplacer = (function(
    string,
    string,
    string,
    vec<string>,
    Validator,
): string);
case type RuleNames = string | vec<string>;
// An after-validation hook: a closure, or an object with an after()
// method in place of Laravel's invokable and after() objects.
case type AfterValidationHook = AfterValidationCallback
    | \HackCompat\Validation\AfterRule;
case type AfterValidationCallbacks = AfterValidationHook
    | vec<AfterValidationHook>;

type ValidationExceptionFactory = (function(Validator): ValidationException);

final class Validator implements \Illuminate\Contracts\Validation\Validator {
    private ?ValidationExceptionFactory $exception = null;
    // The Presence Verifier implementation.
    private ?PresenceVerifierInterface $presenceVerifier = null;
    // The container instance.
    /* HAKANA_IGNORE[UnusedPrivateProperty] Laravel API: held for class-based extensions. */
    private ?\Illuminate\Contracts\Container\Container $container = null;
    use Concerns\FormatsMessages, Concerns\ValidatesAttributes;

    private dict<string, vec<string>> $errors = dict[];
    // Laravel rules by concrete attribute, for hasRule() and getRule().
    private dict<string, vec<\HackCompat\Validation\Check>> $rules = dict[];
    private dict<string, vec<\HackCompat\Validation\Check>> $fieldRules =
        dict[];
    // Rules from setRules() and addRules() as given, and as Checks and
    // typed rules after conditional, nested and string rules are expanded
    // against the current data. The prepared rules are checked on each run.
    private vec<(string, RuleSet)> $declaredRules = vec[];
    // The paths given to field(), as written ("items.*", "profile\.name").
    private keyset<string> $fieldPatterns = keyset[];
    private vec<(string, vec<\Hacklar\Rule>)> $preparedRules = vec[];
    private dict<string, dict<string, vec<string>>> $failedRules = dict[];
    private dict<string, dict<string, vec<string>>> $fieldFailedRules = dict[];
    private keyset<string> $excludeAttributes = keyset[];
    private keyset<string> $fieldExcludeAttributes = keyset[];
    // The data keys of attributes whose keys hold dots, such as
    // vec["foo.bar"] for the attribute "foo.bar" under the rule "foo\.bar".
    private dict<string, vec<arraykey>> $attributeKeys = dict[];
    public dict<string, ValidatorExtension> $extensions = dict[];
    // Whether validated() leaves out the keys without rules under an
    // attribute that has an array or list rule and rules beneath it.
    public bool $excludeUnvalidatedArrayKeys = false;

    // The validation rules that imply the field is a file.
    private vec<string> $fileRules = vec[
        'Between',
        'Dimensions',
        'Extensions',
        'File',
        'Image',
        'Max',
        'Mimes',
        'Mimetypes',
        'Min',
        'Size',
    ];

    private vec<string> $implicitRules = vec[
        'Accepted',
        'AcceptedIf',
        'Declined',
        'DeclinedIf',
        'Filled',
        'Missing',
        'MissingIf',
        'MissingUnless',
        'MissingWith',
        'MissingWithAll',
        'Present',
        'PresentIf',
        'PresentUnless',
        'PresentWith',
        'PresentWithAll',
        'Required',
        'RequiredIf',
        'RequiredIfAccepted',
        'RequiredIfDeclined',
        'RequiredUnless',
        'RequiredWith',
        'RequiredWithAll',
        'RequiredWithout',
        'RequiredWithoutAll',
    ];
    private vec<string> $dependentRules = vec[
        'After',
        'AfterOrEqual',
        'Before',
        'BeforeOrEqual',
        'Confirmed',
        'Different',
        'ExcludeIf',
        'ExcludeUnless',
        'ExcludeWith',
        'ExcludeWithout',
        'Gt',
        'Gte',
        'Lt',
        'Lte',
        'AcceptedIf',
        'DeclinedIf',
        'RequiredIf',
        'RequiredIfAccepted',
        'RequiredIfDeclined',
        'RequiredUnless',
        'RequiredWith',
        'RequiredWithAll',
        'RequiredWithout',
        'RequiredWithoutAll',
        'PresentIf',
        'PresentUnless',
        'PresentWith',
        'PresentWithAll',
        'Prohibited',
        'ProhibitedIf',
        'ProhibitedIfAccepted',
        'ProhibitedIfDeclined',
        'ProhibitedUnless',
        'Prohibits',
        'MissingIf',
        'MissingUnless',
        'MissingWith',
        'MissingWithAll',
        'Same',
        'Unique',
    ];
    private vec<string> $excludeRules = vec[
        'Exclude',
        'ExcludeIf',
        'ExcludeUnless',
        'ExcludeWith',
        'ExcludeWithout',
    ];
    private vec<string> $defaultNumericRules =
        vec['Numeric', 'Integer', 'Decimal'];
    private vec<AfterValidationCallback> $afterCallbacks = vec[];
    private ?\Illuminate\Support\MessageBag $activeErrors = null;
    private ?\Illuminate\Support\MessageBag $checkedErrors = null;
    private ValidationSelection $selection;
    private bool $stopOnFirstFailure = false;

    // The Translator implementation.
    private Translator $translator;

    // Laravel's English validation lines, read once from the lang files
    // for validators made without a translator.
    private static ?dict<arraykey, mixed> $defaultLines = null;

    // The fields a precognitive request validates, or null for all.
    private ?PrecognitiveFields $precognitiveFields = null;

    // Laravel's constructor: the translator, the data, the rules, custom
    // messages and attribute names. Messages and attribute names are flat
    // here: nested lines such as ['max' => ['string' => ...]] are keyed
    // "max.string". Without a translator the validator uses one holding
    // Laravel's English validation lines.
    public function __construct(
        ?Translator $translator,
        private dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules = dict[],
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ) {
        $this->translator = $translator ?? self::defaultTranslator();
        $this->selection = new ValidationSelection();
        $this->customMessages = $messages;
        $this->customAttributes = $attributes;
        $this->setRules($rules);
    }

    // Limits validation to the fields a precognitive request names. Laravel
    // filters the FormRequest's rules instead; here the validator skips the
    // other attributes.
    public function setPrecognitiveFields(?PrecognitiveFields $fields): this {
        $this->precognitiveFields = $fields;
        $this->checkedErrors = null;
        return $this;
    }

    // A translator over Laravel's English validation lines, as the
    // TranslationServiceProvider's loader would read them.
    private static function defaultTranslator(): Translator {
        $lines = self::$defaultLines;
        if ($lines is null) {
            $lines = (
                new FileLoader(
                    new \Illuminate\Filesystem\Filesystem(),
                    __DIR__.'/../Translation/lang',
                )
            )
                ->load('en', 'validation');
            self::$defaultLines = $lines;
        }
        return new DefaultTranslator(
            (new ArrayLoader())->addMessages('en', 'validation', $lines),
            'en',
        );
    }

    public function getData(): dict<arraykey, mixed> {
        return $this->data;
    }

    public function after(AfterValidationCallbacks $callback): this {
        foreach (
            $callback is vec<_> ? $callback : vec[$callback] as $registered
        ) {
            $this->afterCallbacks[] = $registered
                is \HackCompat\Validation\AfterRule
                ? (Validator $validator) ==> $registered->after($validator)
                : $registered;
            $this->checkedErrors = null;
        }
        return $this;
    }

    public function passes(): bool {
        return ($this->activeErrors ?? $this->runAfterCallbacks())->isEmpty();
    }

    public function fails(): bool {
        return !$this->passes();
    }

    // The messages of the last run, which later calls return until the
    // rules, data or messages change; messages added to the bag stay.
    public function errors(): \Illuminate\Support\MessageBag {
        return $this->activeErrors ??
            $this->checkedErrors ??
            $this->runAfterCallbacks();
    }

    public function stopOnFirstFailure(bool $stopOnFirstFailure = true): this {
        $this->stopOnFirstFailure = $stopOnFirstFailure;
        return $this;
    }

    public static function bail(): \Hacklar\Rule {
        return
            new \Hacklar\ValidationRule($_value ==> null, false, false, true);
    }

    public static function text(int $max): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string && \mb_strlen($v, 'UTF-8') <= $max
                ? null
                : 'Enter text of at most '.(string)$max.' characters.',
        );
    }
    public static function email(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string &&
                \filter_var($v, \FILTER_VALIDATE_EMAIL) !== false
                ? null
                : 'Enter a valid email address.',
        );
    }
    public static function positiveInteger(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==>
                \filter_var($v, \FILTER_VALIDATE_INT) !== false && (int)$v > 0
                    ? null
                    : 'Enter a positive integer.',
        );
    }
    public static function required(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is null ||
                ($v is string && Str\trim($v) === '') ||
                (($v is vec<_> || $v is dict<_, _>) && C\is_empty($v))
                ? 'This field is required.'
                : null,
            true,
        );
    }
    public static function nullable(\Hacklar\Rule $rule): \Hacklar\Rule {
        invariant(
            !($rule is \HackCompat\Validation\Check) &&
                !($rule is string) &&
                !($rule is \HackCompat\Validation\RuleObject),
            'Combine Laravel rules with the "nullable" rule instead',
        );
        return new \Hacklar\ValidationRule(
            $v ==> $v is null
                ? null
                : (
                    $rule is \Hacklar\ValidationRule
                        ? ($rule->validate)($v)
                        : $rule($v)
                ),
            false,
            true,
        );
    }
    public static function oneOf(keyset<arraykey> $allowed): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> ($v is string || $v is num || $v is bool) &&
                C\any($allowed, $a ==> (string)$a === (string)$v)
                ? null
                : 'Select a supported value.',
        );
    }
    public static function number(num $min, num $max): \Hacklar\Rule {
        invariant($min <= $max, 'Invalid numeric range');
        return new \Hacklar\ValidationRule(
            $v ==> ($v is num || $v is string) &&
                \is_numeric($v) &&
                (float)$v >= $min &&
                (float)$v <= $max
                ? null
                : 'Enter a number in the allowed range.',
        );
    }
    public static function listOf(int $min, int $max): \Hacklar\Rule {
        invariant($min >= 0 && $min <= $max, 'Invalid list size');
        return new \Hacklar\ValidationRule(
            $v ==> $v is vec<_> && C\count($v) >= $min && C\count($v) <= $max
                ? null
                : 'Provide a list of the allowed size.',
        );
    }
    public static function distinct(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule($v ==> {
            if (!($v is vec<_>)) return 'Expected a list.';
            $seen = vec[];
            foreach ($v as $item) {
                if (C\any($seen, $old ==> \HH\Lib\Legacy_FIXME\eq($old, $item)))
                    return 'List values must be distinct.';
                $seen[] = $item;
            }
            return null;
        });
    }
    public static function pattern(
        \HH\Lib\Regex\Pattern<\HH\Lib\Regex\Match> $pattern,
    ): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v is string && \HH\Lib\Regex\matches($v, $pattern)
                ? null
                : 'The format is invalid.',
        );
    }
    public static function accepted(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule(
            $v ==> $v === true ||
                $v === 1 ||
                (
                    $v is string &&
                    C\contains(keyset['yes', 'on', '1', 'true'], $v)
                )
                ? null
                : 'This field must be accepted.',
            true,
        );
    }
    public static function date(): \Hacklar\Rule {
        return new \Hacklar\ValidationRule($v ==> {
            if ($v is \DateTimeInterface) return null;
            if (!($v is string || $v is num)) return 'Enter a valid date.';
            try {
                if (\strtotime((string)$v) === false)
                    return 'Enter a valid date.';
            } catch (\Exception $_) {
                return 'Enter a valid date.';
            }
            $parts = self::parseDate((string)$v) as dict<_, _>;
            return \checkdate(
                (int)($parts['month'] ?? 0),
                (int)($parts['day'] ?? 0),
                (int)($parts['year'] ?? 0),
            )
                ? null
                : 'Enter a valid calendar date.';
        });
    }
    private static function parseDate(string $value): mixed {
        return \date_parse($value);
    }
    public function same(string $field, string $other): void {
        if (
            $this->shouldStop() ||
            !$this->validatesAttribute(Str\replace($field, '.', '\\.'))
        ) return;
        if (
            !C\contains_key($this->data, $field) ||
            !C\contains_key($this->data, $other) ||
            $this->data[$field] !== $this->data[$other]
        )
            $this->add($field, 'The two fields must match.');
    }
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function sometimes(
        string $attribute,
        RuleSet $rules,
        (function(dict<arraykey, mixed>): bool) $callback,
    ): this {
        // As in Laravel, the attribute's wildcard expansion is registered
        // ahead of the existing ones, so its pattern is the primary
        // attribute of the keys it matches even when no rules are added.
        $exploded = (new ValidationRuleParser($this->data))
            ->explode(dict[$attribute => $rules]);
        $implicit = dict[];
        foreach ($exploded['implicitAttributes'] as $pattern => $attributes)
            $implicit[$pattern] = keyset($attributes);
        foreach ($this->implicitAttributes as $pattern => $attributes)
            $implicit[$pattern] = $attributes;
        $this->implicitAttributes = $implicit;
        if ($callback($this->data)) $this->field($attribute, $rules);
        return $this;
    }

    // Checks $rules against the attributes $path matches now, keeping the
    // errors across later runs.
    public function field(string $path, RuleSet $rules): void {
        $this->checkedErrors = null;
        $this->fieldPatterns[] = $path;
        foreach ($this->prepareRules($path, $rules) as list($path, $prepared)) {
            $segments = self::validationSegments($path);
            $this->walk(
                $this->data,
                $segments,
                0,
                vec[],
                $prepared,
                true,
                $path,
                true,
            );
            $this->fieldRules = $this->rules;
            $this->walk(
                $this->data,
                $segments,
                0,
                vec[],
                $prepared,
                true,
                $path,
                false,
            );
        }
    }

    // An attribute's rules as Checks and typed rules: conditional rules
    // are resolved against the data, rule strings and stringable rule
    // objects parsed, and Rule objects wrapped, as Laravel's
    // ValidationRuleParser prepares them. Nested Rule::forEach() rules are
    // compiled for each attribute the path matches now, as Laravel's
    // explode() does, so they yield one entry per concrete attribute.
    private function prepareRules(
        string $path,
        RuleSet $rules,
    ): vec<(string, vec<\Hacklar\Rule>)> {
        $rules = ValidationRuleParser::filterConditionalRules(
            dict[$path => $rules],
            $this->data,
        )[$path];
        $parser = new ValidationRuleParser($this->data);
        $nested = $rules is vec<_>
            ? C\any(
                $rules,
                $rule ==> $rule
                    is \Illuminate\Contracts\Validation\CompilableRules,
            )
            : $rules is \Illuminate\Contracts\Validation\CompilableRules;
        if (!$nested)
            return vec[tuple(
                $path,
                ValidationRuleParser::toChecks(
                    $parser->explodeExplicitRule($rules, $path),
                ),
            )];

        $exploded = $parser->explode(dict[$path => $rules]);
        foreach ($exploded['implicitAttributes'] as $pattern => $attributes) {
            $this->implicitAttributes[$pattern] = Keyset\union(
                $this->implicitAttributes[$pattern] ?? keyset[],
                keyset($attributes),
            );
        }
        return Vec\map_with_key(
            $exploded['rules'],
            ($attribute, $list) ==>
                tuple($attribute, ValidationRuleParser::toChecks($list)),
        );
    }

    private static function validationSegments(string $path): vec<string> {
        $segments = vec[];
        $part = '';
        $length = Str\length($path);
        for ($i = 0; $i < $length; $i++) {
            $character = $path[$i];
            if ($character === '\\' && ($path[$i + 1] ?? '') === '.') {
                $part .= '.';
                $i++;
            } else if ($character === '.') {
                $segments[] = $part;
                $part = '';
            } else {
                $part .= $character;
            }
        }
        $segments[] = $part;
        return $segments;
    }

    private function validatesAttribute(string $attribute): bool {
        $fields = $this->precognitiveFields;
        return $fields is null || $fields->includes($attribute);
    }

    private function walk(
        mixed $node,
        vec<string> $path,
        int $i,
        vec<arraykey> $concrete,
        vec<\Hacklar\Rule> $rules,
        bool $present,
        string $pattern,
        bool $register,
    ): void {
        if (!$register && $this->shouldStop()) return;

        if ($i === C\count($path)) {
            $name = Str\join(Vec\map($concrete, $key ==> (string)$key), '.');
            // Laravel encodes the dots inside data keys; here the attribute
            // joins keys with plain dots, so keep the keys to read it by.
            if (C\any($concrete, $key ==> Str\contains((string)$key, '.')))
                $this->attributeKeys[$name] = $concrete;
            if ($register) {
                $this->registerRules($name, $pattern, $rules);
                return;
            }
            $fields = $this->precognitiveFields;
            if ($fields is nonnull) {
                $attribute = Str\join(
                    Vec\map(
                        $concrete,
                        $part ==> Str\replace((string)$part, '.', '\\.'),
                    ),
                    '.',
                );
                if (!$fields->includes($attribute)) return;
            }

            $selection = $this->declare($concrete);
            $selection->selected = false;
            foreach ($rules as $rule) {
                if (!($rule is \HackCompat\Validation\Check))
                    $selection->typedRule = true;
                else if (C\contains(vec['Array', 'List'], $rule->name))
                    $selection->arrayRule = true;
            }
            $nullable = C\any(
                $rules,
                $rule ==> $rule is \Hacklar\ValidationRule && $rule->nullable,
            ) ||
                $this->hasRule($name, 'Nullable');
            $bail = C\any(
                $rules,
                $rule ==> $rule is \Hacklar\ValidationRule && $rule->bail,
            ) ||
                $this->hasRule($name, 'Bail');
            foreach ($rules as $rule) {
                if ($this->shouldBeExcluded($name)) break;
                if ($rule is \HackCompat\Validation\Check) {
                    $this->validateAttribute($name, $rule, $node);
                    if (
                        $this->shouldBeExcluded($name) ||
                        $this->shouldStopValidating($name)
                    ) break;
                    continue;
                }
                $implicit = $rule is \Hacklar\ValidationRule && $rule->implicit;
                if (
                    !$implicit &&
                    (
                        !$present ||
                        ($node is string && Str\trim($node) === '') ||
                        ($nullable && $node is null)
                    )
                ) continue;
                if (
                    $rule is string ||
                    $rule is \HackCompat\Validation\RuleObject
                )
                    continue;
                $error = $rule is \Hacklar\ValidationRule
                    ? ($rule->validate)($node)
                    : $rule($node);
                if ($error is nonnull) {
                    $this->add($name, $error);
                    if ($bail || $implicit) break;
                }
            }
            $selection->selected = $present && !$this->shouldBeExcluded($name);
            return;
        }

        $segment = $path[$i];
        $container = $node is vec<_> || $node is dict<_, _> ? $node : null;
        if ($segment === '*') {
            if ($container is null) return;
            foreach ($container as $index => $item) {
                $this->walk(
                    $item,
                    $path,
                    $i + 1,
                    Vec\concat($concrete, vec[$index]),
                    $rules,
                    true,
                    $pattern,
                    $register,
                );
                if (!$register && $this->shouldStop()) break;
            }
            return;
        }

        $key =
            $container is null ? $segment : DataPath::key($container, $segment);
        $exists = $container is nonnull && C\contains_key($container, $key);
        $this->walk(
            $exists ? \HH\idx($container, $key) : null,
            $path,
            $i + 1,
            Vec\concat($concrete, vec[$key]),
            $rules,
            $exists,
            $pattern,
            $register,
        );
    }

    private function declare(vec<arraykey> $path): ValidationSelection {
        $selection = $this->selection;
        foreach ($path as $key) {
            $child = $selection->children[$key] ?? new ValidationSelection();
            $selection->children[$key] = $child;
            $selection = $child;
        }
        return $selection;
    }

    public function validated(): dict<arraykey, mixed> {
        $this->check();
        // Laravel's passes() removes the excluded attributes from the data.
        $data = $this->data;
        if (C\is_empty($this->excludeAttributes))
            return $this->project($data, $this->selection);
        \Illuminate\Support\Arr::forget(
            inout $data,
            vec($this->excludeAttributes),
        );
        return self::restoreLists(
            $this->project($data, $this->selection),
            $this->data,
        );
    }

    // Arr::forget() turns a vec into a dict; the lists of the input that
    // are still lists become vecs again.
    private static function restoreLists(
        dict<arraykey, mixed> $result,
        KeyedContainer<arraykey, mixed> $original,
    ): dict<arraykey, mixed> {
        foreach ($result as $key => $value) {
            $source = $original[$key] ?? null;
            if (!($value is dict<_, _>) || !($source is KeyedContainer<_, _>))
                continue;
            $restored = self::restoreLists($value, $source);
            $result[$key] = $source is vec<_> && \HH\is_list_like($restored)
                ? vec($restored)
                : $restored;
        }
        return $result;
    }

    public function safe(): ValidatedInput {
        return new ValidatedInput($this->validated());
    }

    // The validated input. An attribute with rules beneath it is kept
    // whole unless excludeUnvalidatedArrayKeys is on and it has an array
    // or list rule, as Laravel's validated() and parentRuleKeys() decide.
    // Typed rules from field() keep only the declared fields beneath.
    private function project(
        KeyedContainer<arraykey, mixed> $input,
        ValidationSelection $selection,
    ): dict<arraykey, mixed> {
        $result = dict[];
        foreach ($input as $key => $value) {
            $field = $selection->children[$key] ?? null;
            if ($field is null) continue;
            if (
                ($value is vec<_> || $value is dict<_, _>) &&
                !C\is_empty($field->children)
            ) {
                if (
                    $field->selected &&
                    !$field->typedRule &&
                    !($this->excludeUnvalidatedArrayKeys && $field->arrayRule)
                ) {
                    $result[$key] = $value;
                    continue;
                }
                $children = $this->project($value, $field);
                if (!C\is_empty($children)) {
                    $result[$key] =
                        $value is vec<_> && \HH\is_list_like($children)
                            ? vec($children)
                            : $children;
                }
            } else if ($field->selected) {
                $result[$key] = $value;
            }
        }
        return $result;
    }

    public function add(string $field, string $message): void {
        $active = $this->activeErrors;
        if ($active is nonnull) {
            $active->add($field, $message);
            return;
        }

        // A MessageBag keeps each message once per key.
        $messages = $this->errors[$field] ?? vec[];
        if (C\contains($messages, $message)) return;
        $messages[] = $message;
        $this->errors[$field] = $messages;
        $this->checkedErrors = null;
    }
    /**
     * Laravel's exists rule. Rules here are synchronous, so the database
     * checks are async methods the caller awaits; table and column names
     * come from the application and values are parameterized. A list value
     * passes when every distinct item exists.
     */
    public async function validateExists(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        mixed $value,
    ): Awaitable<bool> {
        if ($value is vec<_>) {
            $values = vec[];
            foreach ($value as $item) {
                if (!($item is null || $item is arraykey || $item is float))
                    return false;
                $values[] = $item;
            }
            $distinct = \HH\Lib\Vec\unique_by($values, $v ==> (string)$v);
            if (C\is_empty($distinct)) return true;
            return
                await $this->getExistCount($db, $table, $column, $distinct) >=
                    C\count($distinct);
        }
        if (!($value is null || $value is arraykey || $value is float))
            return false;
        return
            await $this->getExistCount($db, $table, $column, vec[$value]) > 0;
    }

    protected async function getExistCount(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): Awaitable<int> {
        $result = await $db->execute(
            \Hacklar\Sql::raw('SELECT COUNT(DISTINCT ')
                ->then(\Hacklar\Sql::identifier($column))
                ->then(\Hacklar\Sql::raw(') AS aggregate FROM '))
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(\Hacklar\Sql::inList($column, $values)),
        );
        return (int)($result['rows'][0]['aggregate'] ?? 0);
    }

    // Laravel's unique rule, optionally ignoring the row whose $idColumn
    // is $ignore.
    public async function validateUnique(
        \Hacklar\Executor $db,
        string $table,
        string $column,
        \HackCompat\Scalar $value,
        ?\HackCompat\Scalar $ignore = null,
        string $idColumn = 'id',
    ): Awaitable<bool> {
        $query = \Hacklar\Sql::raw('SELECT COUNT(*) AS aggregate FROM ')
            ->then(\Hacklar\Sql::identifier($table))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then(
                \Hacklar\Sql::compare($column, \Hacklar\Comparison::EQ, $value),
            );
        if ($ignore is nonnull)
            $query = $query->then(\Hacklar\Sql::raw(' AND '))
                ->then(
                    \Hacklar\Sql::compare(
                        $idColumn,
                        \Hacklar\Comparison::NE,
                        $ignore,
                    ),
                );
        $result = await $db->execute($query);
        return (int)($result['rows'][0]['aggregate'] ?? 0) === 0;
    }

    // Remove the given attribute from the data and the rules.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function removeAttribute(string $attribute): void {
        $this->data = self::withoutPath(
            $this->data,
            self::validationSegments($attribute),
        );
        unset($this->rules[$attribute]);
        $this->checkedErrors = null;
    }

    private static function withoutPath(
        dict<arraykey, mixed> $data,
        vec<string> $segments,
    ): dict<arraykey, mixed> {
        if (C\is_empty($segments)) return $data;
        $key = DataPath::key($data, $segments[0]);
        if (!C\contains_key($data, $key)) return $data;
        if (C\count($segments) === 1) {
            unset($data[$key]);
            return $data;
        }
        $child = $data[$key];
        if ($child is KeyedContainer<_, _>)
            $data[$key] =
                self::withoutPath(dict($child), Vec\drop($segments, 1));
        return $data;
    }

    // The keys of the parents of each rule's attribute.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function parentRuleKeys(): keyset<string> {
        $parents = keyset[];
        foreach (Vec\keys($this->getRules()) as $key) {
            $segments = Str\split($key, '.');
            for ($i = C\count($segments) - 1; $i > 0; $i--)
                $parents[] = Str\join(Vec\take($segments, $i), '.');
        }
        return $parents;
    }

    // A unique or exists rule runs only when the attribute has no error
    // yet.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function hasNotFailedPreviousRuleIfPresenceRule(
        string $rule,
        string $attribute,
    ): bool {
        return !C\contains(vec['Unique', 'Exists'], $rule) ||
            !$this->errors()->has($attribute);
    }

    // Get the column name for an exists or unique query: the rule's
    // column parameter, or one guessed from the attribute.
    public function getQueryColumn(
        vec<string> $parameters,
        string $attribute,
    ): string {
        $column = $parameters[1] ?? null;
        return $column is nonnull && $column !== 'NULL'
            ? $column
            : $this->guessColumnForQuery($attribute);
    }

    // Guess the database column from the attribute name: the last segment
    // of an attribute expanded from a wildcard.
    public function guessColumnForQuery(string $attribute): string {
        $last = C\lastx(Str\split($attribute, '.'));
        foreach ($this->implicitAttributes as $expanded) {
            if (C\contains_key($expanded, $attribute) && !\is_numeric($last))
                return $last;
        }
        return $attribute;
    }

    // Parse "connection.table" into the connection, the table and the id
    // column. Laravel also takes a model class name; tables are named
    // here, so the id column is null.
    public function parseTable(string $table): (?string, string, ?string) {
        if (!Str\contains($table, '.')) return tuple(null, $table, null);
        list($connection, $name) = Str\split($table, '.', 2);
        return tuple($connection, $name, null);
    }

    // The extra where conditions of a unique or exists rule, as column and
    // value pairs. Laravel turns a repeated column into a query closure;
    // the first value of a column is kept here.
    protected function getExtraConditions(
        vec<string> $segments,
    ): dict<string, string> {
        $extra = dict[];
        for ($i = 0; $i + 1 < C\count($segments); $i += 2) {
            $column = $segments[$i];
            if (!C\contains_key($extra, $column))
                $extra[$column] = $segments[$i + 1];
        }
        return $extra;
    }

    // Get the excluded ID column and value for the unique rule.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getUniqueIds(
        ?string $idColumn,
        vec<string> $parameters,
    ): (string, ?arraykey) {
        return tuple(
            $idColumn ?? $parameters[3] ?? 'id',
            $this->prepareUniqueId($parameters[2] ?? 'null'),
        );
    }

    // Prepare the given ID for querying: "[field]" reads the field's
    // value, "null" is null and an integer string an int.
    protected function prepareUniqueId(string $id): ?arraykey {
        $field = Regex\first_match($id, re'/\[(.*)\]/');
        $value = $field is null ? $id : $this->getValue($field[1]);
        if (!($value is arraykey)) return null;
        $value = (string)$value;
        if (Str\lowercase($value) === 'null') return null;
        $int = \filter_var($value, \FILTER_VALIDATE_INT);
        return $int is int ? $int : $value;
    }

    // Get the extra conditions for a unique rule.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getUniqueExtra(
        vec<string> $parameters,
    ): dict<string, string> {
        return C\count($parameters) > 4
            ? $this->getExtraConditions(Vec\drop($parameters, 4))
            : dict[];
    }

    // Pass application-defined table and column names. Values are parameterized.
    public async function presence(
        \Hacklar\Executor $db,
        string $field,
        string $table,
        string $column,
        \HackCompat\Scalar $value,
        bool $mustExist,
    ): Awaitable<void> {
        if ($this->shouldStop() || !$this->validatesAttribute($field)) return;
        $result = await $db->execute(
            \Hacklar\Sql::raw('SELECT 1 AS present FROM ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(
                    \Hacklar\Sql::compare(
                        $column,
                        \Hacklar\Comparison::EQ,
                        $value,
                    ),
                )
                ->then(\Hacklar\Sql::raw(' LIMIT 1')),
        );
        if ($mustExist === C\is_empty($result['rows'])) {
            $this->add(
                $field,
                $mustExist
                    ? 'The selected value does not exist.'
                    : 'This value is already in use.',
            );
        }
    }
    private function shouldStop(): bool {
        return $this->stopOnFirstFailure &&
            ($this->activeErrors?->isNotEmpty() ?? !C\is_empty($this->errors));
    }

    private function runAfterCallbacks(): \Illuminate\Support\MessageBag {
        // Eager rule errors persist across runs. Callback errors belong to this run.
        $active = new \Illuminate\Support\MessageBag($this->errors);
        $this->activeErrors = $active;
        $this->checkedErrors = null;
        $this->failedRules = $this->fieldFailedRules;
        $this->excludeAttributes = $this->fieldExcludeAttributes;
        $this->distinctValues = dict[];
        $this->distinctValueGroups = dict[];
        try {
            // As Laravel's rule parser moves expanded wildcard rules after
            // the others, those run last.
            $ordered = Vec\concat(
                Vec\filter(
                    $this->preparedRules,
                    $prepared ==> !Str\contains($prepared[0], '*'),
                ),
                Vec\filter(
                    $this->preparedRules,
                    $prepared ==> Str\contains($prepared[0], '*'),
                ),
            );
            foreach ($ordered as list($path, $rules)) {
                if ($this->shouldStop()) break;
                $this->walk(
                    $this->data,
                    self::validationSegments($path),
                    0,
                    vec[],
                    $rules,
                    true,
                    $path,
                    false,
                );
            }
            foreach ($this->afterCallbacks as $callback)
                $callback($this);
            $this->checkedErrors = $active;
            return $active;
        } finally {
            $this->activeErrors = null;
        }
    }

    public function check(): void {
        if ($this->errors()->isEmpty()) return;
        $exception = $this->exception;
        throw $exception is null
            ? new \Illuminate\Validation\ValidationException($this)
            : $exception($this);
    }

    // Laravel takes a ValidationException subclass name; here a factory
    // builds the exception from the validator.
    public function getException(): ?ValidationExceptionFactory {
        return $this->exception;
    }

    public function setException(?ValidationExceptionFactory $exception): this {
        $this->exception = $exception;
        return $this;
    }

    protected function currentNumericRules(): vec<string> {
        return $this->numericRules;
    }

    private function registerRules(
        string $attribute,
        string $pattern,
        vec<\Hacklar\Rule> $rules,
    ): void {
        $checks = vec[];
        foreach ($rules as $rule) {
            if ($rule is \HackCompat\Validation\Check) $checks[] = $rule;
        }
        $this->rules[$attribute] =
            Vec\concat($this->rules[$attribute] ?? vec[], $checks);
        if (Str\contains($pattern, '*')) {
            $expanded = $this->implicitAttributes[$pattern] ?? keyset[];
            $expanded[] = $attribute;
            $this->implicitAttributes[$pattern] = $expanded;
        }
    }

    protected function validateAttribute(
        string $attribute,
        \HackCompat\Validation\Check $rule,
        mixed $value,
    ): void {
        $name = $rule->name;
        $custom = $rule->customRule;
        if ($custom is nonnull) {
            if ($this->isValidatableCustomRule($custom, $attribute, $value))
                $this->validateUsingCustomRule($attribute, $value, $custom);
            return;
        }
        $parameters = $rule->parameters;
        if ($this->dependsOnOtherFields($name)) {
            $keys = $this->getExplicitKeys($attribute);
            if (!C\is_empty($keys))
                $parameters =
                    $this->replaceAsterisksInParameters($parameters, $keys);
        }
        if (!$this->isValidatable($name, $attribute, $value)) return;
        // A file that failed to upload fails with "uploaded" when a rule
        // implies it is a file, or the field is required.
        if (
            $value is \Illuminate\Http\UploadedFile &&
            !$value->isValid() &&
            $this->hasRule(
                $attribute,
                Vec\concat($this->fileRules, $this->implicitRules),
            )
        ) {
            $this->addFailure($attribute, 'uploaded', vec[]);
            return;
        }
        $this->numericRules = $this->defaultNumericRules;
        if ($rule->passes($this, $attribute, $value, $parameters)) return;
        $message = $rule->message;
        if ($message is null || C\contains($this->excludeRules, $name)) {
            $this->addFailure($attribute, $name, $parameters);
            return;
        }
        if ($this->dependsOnOtherFields($name))
            $parameters = $this->replaceDotPlaceholderInParameters($parameters);
        $this->add(
            $attribute,
            $this->makeReplacements($message, $attribute, $name, $parameters),
        );
        $this->recordFailure($attribute, $name, $parameters);
    }

    // Laravel's isValidatable() for a rule object: it runs for missing and
    // empty values only when it is an ImplicitRule.
    private function isValidatableCustomRule(
        \Illuminate\Contracts\Validation\Rule $rule,
        string $attribute,
        mixed $value,
    ): bool {
        $implicit = $rule is \Illuminate\Contracts\Validation\ImplicitRule;
        $present = $value is string && Str\trim($value) === ''
            ? $implicit
            : $this->hasValue($attribute) || $implicit;
        return $present &&
            $this->passesOptionalCheck($attribute) &&
            (
                $implicit ||
                !$this->hasRule($attribute, 'Nullable') ||
                !$this->hasValue($attribute) ||
                $this->getValue($attribute) is nonnull
            );
    }

    // Validate an attribute using a custom rule object. Failures are keyed
    // by the rule's class name (the wrapped ValidationRule's for
    // InvokableValidationRule), as are custom messages.
    protected function validateUsingCustomRule(
        string $attribute,
        mixed $value,
        \Illuminate\Contracts\Validation\Rule $rule,
    ): void {
        $ruleClass = $rule is InvokableValidationRule
            ? \get_class($rule->invokable())
            : \get_class($rule);

        // The Email, File and Password rules validate the attribute again
        // with a nested validator, so, as Laravel passes them the
        // placeholder-encoded attribute, they get the attribute with the
        // dots inside its data keys escaped, displayed as the original.
        $ruleAttribute = $attribute;
        $keys = $this->attributeKeys[$attribute] ?? null;
        if (
            $keys is nonnull &&
            (
                $rule is Rules\Email ||
                $rule is Rules\File ||
                $rule is Rules\Password
            )
        ) {
            $ruleAttribute = Str\join(
                Vec\map($keys, $key ==> Str\replace((string)$key, '.', '\\.')),
                '.',
            );
        }

        if ($rule is \Illuminate\Contracts\Validation\ValidatorAwareRule) {
            if ($ruleAttribute !== $attribute)
                $this->addCustomAttributes(dict[
                    $ruleAttribute =>
                        $this->customAttributes[$attribute] ?? $attribute,
                ]);
            $rule->setValidator($this);
        }

        if ($rule is \Illuminate\Contracts\Validation\DataAwareRule)
            $rule->setData($this->data);

        if ($rule->passes($ruleAttribute, $value)) return;

        $messages = $this->getFromLocalArray($attribute, $ruleClass) ??
            $rule->message();

        if ($messages is string) {
            $messages = $messages === '' ? vec[] : vec[$messages];
        }
        if ($messages is null || C\is_empty($messages))
            $messages = vec[$ruleClass];

        foreach ($messages as $key => $message) {
            $key = $key is string ? $key : $attribute;

            $this->add(
                $key,
                $this->makeReplacements($message, $key, $ruleClass, vec[]),
            );
        }
        $this->recordFailure($attribute, $ruleClass, vec[]);
    }

    protected function dependsOnOtherFields(string $rule): bool {
        return C\contains($this->dependentRules, $rule);
    }

    // The keys a wildcard attribute matched, such as ["1"] for "items.1.id"
    // under "items.*.id".
    protected function getExplicitKeys(string $attribute): vec<string> {
        $pattern = Str\split($this->getPrimaryAttribute($attribute), '.');
        $segments = Str\split($attribute, '.');
        $keys = vec[];
        foreach ($pattern as $index => $part) {
            if ($part === '*' && C\contains_key($segments, $index))
                $keys[] = $segments[$index];
        }
        return $keys;
    }

    // The wildcard pattern an attribute was expanded from, or the attribute.
    protected function getPrimaryAttribute(string $attribute): string {
        foreach ($this->implicitAttributes as $pattern => $expanded) {
            if (C\contains_key($expanded, $attribute)) return $pattern;
        }
        return $attribute;
    }

    protected function replaceAsterisksInParameters(
        vec<string> $parameters,
        vec<string> $keys,
    ): vec<string> {
        return Vec\map($parameters, $field ==> {
            $result = '';
            $next = 0;
            foreach (Str\split($field, '*') as $index => $part) {
                if ($index > 0) {
                    $result .= $keys[$next] ?? '';
                    $next++;
                }
                $result .= $part;
            }
            return $result;
        });
    }

    // Field parameters with escaped dots, such as "user\.name", name
    // the field "user.name" in messages.
    protected function replaceDotPlaceholderInParameters(
        vec<string> $parameters,
    ): vec<string> {
        return Vec\map($parameters, $field ==> Str\replace($field, '\\.', '.'));
    }

    protected function isValidatable(
        string $rule,
        string $attribute,
        mixed $value,
    ): bool {
        if (C\contains($this->excludeRules, $rule)) return true;
        return $this->presentOrRuleIsImplicit($rule, $attribute, $value) &&
            $this->passesOptionalCheck($attribute) &&
            $this->isNotNullIfMarkedAsNullable($rule, $attribute);
    }

    protected function presentOrRuleIsImplicit(
        string $rule,
        string $attribute,
        mixed $value,
    ): bool {
        if ($value is string && Str\trim($value) === '')
            return $this->isImplicit($rule);
        return $this->hasValue($attribute) || $this->isImplicit($rule);
    }

    protected function isImplicit(string $rule): bool {
        return C\contains($this->implicitRules, $rule);
    }

    protected function passesOptionalCheck(string $attribute): bool {
        return !$this->hasRule($attribute, 'Sometimes') ||
            $this->hasValue($attribute);
    }

    protected function isNotNullIfMarkedAsNullable(
        string $rule,
        string $attribute,
    ): bool {
        if ($this->isImplicit($rule) || !$this->hasRule($attribute, 'Nullable'))
            return true;
        return !$this->hasValue($attribute) ||
            $this->getValue($attribute) is nonnull;
    }

    protected function shouldStopValidating(string $attribute): bool {
        if ($this->hasRule($attribute, 'Bail'))
            return $this->activeErrors?->has($attribute) ??
                C\contains_key($this->errors, $attribute);
        $failed = $this->failedRules[$attribute] ?? dict[];
        if (C\contains_key($failed, 'uploaded')) return true;
        return $this->hasRule($attribute, $this->implicitRules) &&
            C\any(Vec\keys($failed), $rule ==> $this->isImplicit($rule));
    }

    // Records that $attribute failed $rule with Laravel's message for it.
    public function addFailure(
        string $attribute,
        string $rule,
        vec<string> $parameters = vec[],
    ): void {
        if (C\contains($this->excludeRules, $rule)) {
            $this->excludeAttribute($attribute);
            return;
        }
        if ($this->dependsOnOtherFields($rule))
            $parameters = $this->replaceDotPlaceholderInParameters($parameters);
        $this->add(
            $attribute,
            $this->makeReplacements(
                $this->getMessage($attribute, $rule),
                $attribute,
                $rule,
                $parameters,
            ),
        );
        $this->recordFailure($attribute, $rule, $parameters);
    }

    private function recordFailure(
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): void {
        $failed = $this->failedRules[$attribute] ?? dict[];
        $failed[$rule] = $parameters;
        $this->failedRules[$attribute] = $failed;
        if ($this->activeErrors is null) {
            $this->fieldFailedRules = $this->failedRules;
            $this->checkedErrors = null;
        }
    }

    protected function excludeAttribute(string $attribute): void {
        $this->excludeAttributes[] = $attribute;
        if ($this->activeErrors is null) {
            $this->fieldExcludeAttributes[] = $attribute;
            $this->checkedErrors = null;
        }
    }

    protected function shouldBeExcluded(string $attribute): bool {
        $prefix = '';
        foreach (Str\split($attribute, '.') as $segment) {
            $prefix .= $segment;
            if (C\contains_key($this->excludeAttributes, $prefix)) return true;
            $prefix .= '.';
        }
        return false;
    }

    // The top-level input whose attributes have no errors. Excluded
    // attributes are left out, as Laravel's passes() removes them.
    public function valid(): dict<arraykey, mixed> {
        $invalid = $this->attributesThatHaveMessages();
        $input = $this->data;
        \Illuminate\Support\Arr::forget(
            inout $input,
            vec($this->excludeAttributes),
        );
        return Dict\filter_keys(
            $input,
            $key ==> !C\contains_key($invalid, (string)$key),
        );
    }

    // The values of the attributes that failed, nested as in the input.
    public function invalid(): dict<arraykey, mixed> {
        $this->errors();
        $result = dict[];
        foreach (Vec\keys($this->failedRules) as $attribute) {
            if (!$this->hasValue($attribute)) continue;
            $result = self::withPath(
                $result,
                self::validationSegments($attribute),
                $this->getValue($attribute),
            );
        }
        return $result;
    }

    protected function attributesThatHaveMessages(): keyset<string> {
        return Keyset\map(
            $this->errors()->keys(),
            $key ==> Str\split((string)$key, '.')[0],
        );
    }

    // Each failed attribute's rules and their parameters.
    public function failed(): dict<string, dict<string, vec<string>>> {
        $this->errors();
        return $this->failedRules;
    }

    public function messages(): \Illuminate\Support\MessageBag {
        return $this->errors();
    }

    public function getMessageBag(): \Illuminate\Support\MessageBag {
        return $this->errors();
    }

    public function hasRule(string $attribute, RuleNames $rules): bool {
        return $this->getRule($attribute, $rules) is nonnull;
    }

    protected function getRule(
        string $attribute,
        RuleNames $rules,
    ): ?(string, vec<string>) {
        $names = $rules is string ? vec[$rules] : $rules;
        foreach ($this->rules[$attribute] ?? vec[] as $rule) {
            if (C\contains($names, $rule->name))
                return tuple($rule->name, $rule->parameters);
        }
        return null;
    }

    public function attributes(): dict<arraykey, mixed> {
        return $this->data;
    }

    // Replaces the input and checks the rules from setRules() against it.
    // Rules passed to field() already ran against the old input.
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;
        $this->rules = $this->fieldRules;
        $this->implicitAttributes = dict[];
        $declared = $this->declaredRules;
        $this->declaredRules = vec[];
        $this->preparedRules = vec[];
        foreach ($declared as list($path, $rules)) {
            $this->declareRules($path, $rules);
        }
        $this->checkedErrors = null;
        return $this;
    }

    // The value at a dot path; "\." escapes a dot inside a key. A path
    // that does not resolve that way is also read with every dot as a
    // separator, as Laravel's Arr::get does, so a key ending in a
    // backslash, such as "matrix.\.0", still resolves. An attribute the
    // rules reached through keys holding dots is read by those keys.
    public function getValue(string $attribute): mixed {
        $keys = $this->attributeKeys[$attribute] ?? null;
        if ($keys is nonnull) return self::lookupKeys($this->data, $keys)[1];
        list($found, $value) =
            self::lookup($this->data, self::validationSegments($attribute));
        if (!$found && Str\contains($attribute, '\\'))
            list($_, $value) =
                self::lookup($this->data, Str\split($attribute, '.'));
        return $value;
    }

    protected function hasValue(string $attribute): bool {
        $keys = $this->attributeKeys[$attribute] ?? null;
        if ($keys is nonnull) return self::lookupKeys($this->data, $keys)[0];
        return self::lookup(
            $this->data,
            self::validationSegments($attribute),
        )[0] ||
            (
                Str\contains($attribute, '\\') &&
                self::lookup($this->data, Str\split($attribute, '.'))[0]
            );
    }

    private static function lookupKeys(
        mixed $node,
        vec<arraykey> $keys,
    ): (bool, mixed) {
        foreach ($keys as $key) {
            if (
                !($node is KeyedContainer<_, _>) || !C\contains_key($node, $key)
            )
                return tuple(false, null);
            $node = $node[$key];
        }
        return tuple(true, $node);
    }

    private static function lookup(
        mixed $node,
        vec<string> $segments,
    ): (bool, mixed) {
        foreach ($segments as $segment) {
            if (!($node is KeyedContainer<_, _>)) return tuple(false, null);
            $key = DataPath::key($node, $segment);
            if (!C\contains_key($node, $key)) return tuple(false, null);
            $node = $node[$key];
        }
        return tuple(true, $node);
    }

    public function setValue(string $attribute, mixed $value): void {
        $this->data = self::withPath(
            $this->data,
            self::validationSegments($attribute),
            $value,
        );
        $this->checkedErrors = null;
    }

    private static function withPath(
        dict<arraykey, mixed> $data,
        vec<string> $segments,
        mixed $value,
    ): dict<arraykey, mixed> {
        $key = DataPath::key($data, $segments[0]);
        if (C\count($segments) === 1) {
            $data[$key] = $value;
            return $data;
        }
        $child = $data[$key] ?? null;
        $data[$key] = self::withPath(
            $child is KeyedContainer<_, _> ? dict($child) : dict[],
            Vec\drop($segments, 1),
            $value,
        );
        return $data;
    }

    public function getRules(
    ): dict<string, vec<\HackCompat\Validation\Check>> {
        return $this->rules;
    }

    public function getRulesWithoutPlaceholders(
    ): dict<string, vec<\HackCompat\Validation\Check>> {
        return $this->rules;
    }

    // Replaces the rules set with setRules() and addRules(). They are
    // checked whenever the errors are read, after the field() rules.
    public function setRules(dict<string, RuleSet> $rules): this {
        $this->declaredRules = vec[];
        $this->preparedRules = vec[];
        $this->rules = $this->fieldRules;
        $this->implicitAttributes = dict[];
        $this->addRules($rules);
        return $this;
    }

    // The rule paths as written, before wildcards expand: the keys of
    // Laravel's rules array, which a form request's FailOnUnknownFields
    // compares the input with.
    public function rulePatterns(): keyset<string> {
        return Keyset\union(
            $this->fieldPatterns,
            Keyset\map($this->declaredRules, $declared ==> $declared[0]),
        );
    }

    public function appendRules(dict<string, RuleSet> $rules): this {
        $this->addRules($rules);
        return $this;
    }

    public function addRules(dict<string, RuleSet> $rules): void {
        foreach ($rules as $path => $list) {
            $this->declareRules($path, $list);
        }
        $this->checkedErrors = null;
    }

    private function declareRules(string $path, RuleSet $rules): void {
        $this->declaredRules[] = tuple($path, $rules);
        foreach ($this->prepareRules($path, $rules) as $prepared) {
            $this->preparedRules[] = $prepared;
            $this->register($prepared[0], $prepared[1]);
        }
    }

    private function register(string $path, vec<\Hacklar\Rule> $rules): void {
        $this->walk(
            $this->data,
            self::validationSegments($path),
            0,
            vec[],
            $rules,
            true,
            $path,
            true,
        );
    }

    public function whenPasses(
        (function(Validator): void) $callback,
        ?(function(Validator): void) $default = null,
    ): this {
        if ($this->passes()) {
            $callback($this);
        } else if ($default is nonnull) {
            $default($this);
        }
        return $this;
    }

    public function whenFails(
        (function(Validator): void) $callback,
        ?(function(Validator): void) $default = null,
    ): this {
        if ($this->fails()) {
            $callback($this);
        } else if ($default is nonnull) {
            $default($this);
        }
        return $this;
    }

    // Throws when validation fails, and returns the validated input.
    public function validate(): dict<arraykey, mixed> {
        return $this->validated();
    }

    public function validateWithBag(string $errorBag): dict<arraykey, mixed> {
        try {
            return $this->validate();
        } catch (ValidationException $e) {
            $e->errorBag = $errorBag;
            throw $e;
        }
    }

    // Messages keyed "attribute.rule", "rule" or "attribute"; * matches
    // one path segment.
    public function setCustomMessages(dict<string, string> $messages): this {
        foreach ($messages as $key => $message)
            $this->customMessages[$key] = $message;
        $this->checkedErrors = null;
        return $this;
    }

    public function setAttributeNames(dict<string, string> $attributes): this {
        $this->customAttributes = $attributes;
        $this->checkedErrors = null;
        return $this;
    }

    public function addCustomAttributes(
        dict<string, string> $attributes,
    ): this {
        foreach ($attributes as $key => $name)
            $this->customAttributes[$key] = $name;
        $this->checkedErrors = null;
        return $this;
    }

    public function setImplicitAttributesFormatter(
        ?(function(string): string) $formatter = null,
    ): this {
        $this->implicitAttributesFormatter = $formatter;
        $this->checkedErrors = null;
        return $this;
    }

    public function setValueNames(
        dict<string, dict<string, string>> $values,
    ): this {
        $this->customValues = $values;
        $this->checkedErrors = null;
        return $this;
    }

    public function addCustomValues(
        dict<string, dict<string, string>> $customValues,
    ): this {
        foreach ($customValues as $key => $values)
            $this->customValues[$key] = $values;
        $this->checkedErrors = null;
        return $this;
    }

    public function setFallbackMessages(dict<string, string> $messages): void {
        $this->fallbackMessages = $messages;
        $this->checkedErrors = null;
    }

    public function addExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addExtension($rule, $extension);
    }

    public function addImplicitExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addImplicitExtension($rule, $extension);
    }

    public function addDependentExtensions(
        dict<string, ValidatorExtension> $extensions,
    ): void {
        foreach ($extensions as $rule => $extension)
            $this->addDependentExtension($rule, $extension);
    }

    // Registers a custom rule. Use it with Validator::extension().
    public function addExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->extensions[self::snake($rule)] = $extension;
        $this->checkedErrors = null;
    }

    public function addImplicitExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->addExtension($rule, $extension);
        $this->implicitRules[] = self::studly($rule);
    }

    public function addDependentExtension(
        string $rule,
        ValidatorExtension $extension,
    ): void {
        $this->addExtension($rule, $extension);
        $this->dependentRules[] = self::studly($rule);
    }

    public function addReplacers(
        dict<string, ValidatorReplacer> $replacers,
    ): void {
        foreach ($replacers as $rule => $replacer)
            $this->addReplacer($rule, $replacer);
    }

    public function addReplacer(
        string $rule,
        ValidatorReplacer $replacer,
    ): void {
        $this->replacers[self::snake($rule)] = $replacer;
        $this->checkedErrors = null;
    }

    // A rule that runs the extension registered under $rule. PHP Laravel
    // reaches extensions through __call; here the rule names one explicitly.
    public static function extension(
        string $rule,
        vec<string> $parameters = vec[],
    ): \HackCompat\Validation\Check {
        return new \HackCompat\Validation\Check(
            self::studly($rule),
            $parameters,
            ($validator, $attribute, $value, $parameters) ==>
                $validator->callExtension(
                    self::snake($rule),
                    $attribute,
                    $value,
                    $parameters,
                ),
        );
    }

    protected function callExtension(
        string $rule,
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $extension = $this->extensions[$rule] ?? null;
        if ($extension is null)
            throw new \BadMethodCallException(
                'Method Illuminate\\Validation\\Validator::validate'.
                self::studly($rule).
                ' does not exist.',
            );
        return $extension($attribute, $value, $parameters, $this);
    }

    // Get the Translator implementation.
    public function getTranslator(): Translator {
        return $this->translator;
    }

    // Set the Translator implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setTranslator(Translator $translator): void {
        $this->translator = $translator;
        $this->checkedErrors = null;
    }

    // Get the Presence Verifier implementation. The exists and unique
    // checks here take an Executor (see validateExists); the verifier is
    // what Factory::make sets, for rules that count through it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPresenceVerifier(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
    ): PresenceVerifierInterface {
        $verifier = $this->presenceVerifier;
        if ($verifier is null)
            throw new \RuntimeException('Presence verifier has not been set.');
        if (
            $connection is nonnull &&
            $verifier is DatabasePresenceVerifierInterface
        )
            $verifier->setConnection($connection);
        return $verifier;
    }

    // Set the Presence Verifier implementation.
    public function setPresenceVerifier(
        PresenceVerifierInterface $presenceVerifier,
    ): void {
        $this->presenceVerifier = $presenceVerifier;
    }

    // Set the IoC container instance.
    public function setContainer(
        \Illuminate\Contracts\Container\Container $container,
    ): void {
        $this->container = $container;
    }

    // Indicate that DNS lookups should be faked.
    public static function fakeDnsLookups(bool $value = true): void {
        self::$fakeDnsLookups = $value;
    }

    // Flush the validator's global state.
    public static function flushState(): void {
        self::$fakeDnsLookups = false;
    }

    public function ensureExponentWithinAllowedRangeUsing(
        (function(int, string, string): bool) $callback,
    ): this {
        $this->ensureExponentWithinAllowedRangeUsing = $callback;
        return $this;
    }

    private static function studly(string $value): string {
        return Str\join(
            Vec\map(
                Vec\filter(
                    Regex\split(
                        Str\replace_every($value, dict['-' => ' ', '_' => ' ']),
                        re"/\s+/",
                    ),
                    $word ==> $word !== '',
                ),
                $word ==> Str\capitalize($word),
            ),
            '',
        );
    }
}

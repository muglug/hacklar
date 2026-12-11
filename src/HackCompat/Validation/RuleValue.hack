namespace HackCompat\Validation;

// A value a rule object compares against, such as In's allowed values or
// RequiredIf's other-field values. Hack enum values are their backing
// values, so Laravel's enum_value() needs no counterpart.
case type RuleValue = int | float | string | bool | null;

// One value, or a list (or other Traversable such as a Collection) of
// values, as Laravel's rule constructors take an array, an Arrayable or
// variadic values.
case type RuleValues = RuleValue
    | Container<RuleValue>
    | \Illuminate\Contracts\Support\Arrayable<arraykey, mixed>;

// Field names: one, or a Hack array of them (Laravel's string|array).
case type RuleFields = string | Container<string>;

// A rule condition: a boolean or a callback returning one.
case type RuleCondition = bool | (function(): bool);

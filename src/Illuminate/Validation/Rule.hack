namespace Illuminate\Validation;

use namespace HH\Lib\C;
use type HackCompat\Validation\{
    RuleCondition,
    RuleFields,
    RuleValue,
    RuleValues,
};
use type Illuminate\Contracts\Validation\CompiledRules;
use type Illuminate\Support\Arr;

// Laravel's Illuminate\Validation\Rule: factories for rule strings and rule
// objects, which a rule list (Hacklar\Rule) takes beside rule strings and
// Checks. Variadic forms such as Rule::in('a', 'b') are kept. Macros are
// not ported.
final abstract class Rule {
    // Create a new conditional rule set.
    public static function when(
        ConditionalRulesCondition $condition,
        RuleSet $rules,
        RuleSet $defaultRules = vec[],
    ): ConditionalRules {
        return new ConditionalRules($condition, $rules, $defaultRules);
    }

    // Create a new conditional rule set that applies when the condition
    // fails.
    public static function unless(
        ConditionalRulesCondition $condition,
        RuleSet $rules,
        RuleSet $defaultRules = vec[],
    ): ConditionalRules {
        return new ConditionalRules($condition, $defaultRules, $rules);
    }

    // Get an array rule builder instance.
    public static function array(
        ?RuleValues $keys = null,
        RuleValue ...$rest
    ): Rules\ArrayRule {
        return new Rules\ArrayRule($keys, ...$rest);
    }

    // Get an array_keys rule builder instance.
    public static function arrayKeys(
        RuleValues $keys,
        RuleValue ...$rest
    ): Rules\ArrayKeys {
        return new Rules\ArrayKeys($keys, ...$rest);
    }

    // Create a new nested rule set.
    public static function forEach(NestedRulesCallback $callback): NestedRules {
        return new NestedRules($callback);
    }

    // Get an any_of rule builder instance.
    public static function anyOf(vec<NestedRuleSet> $rules): Rules\AnyOf {
        return new Rules\AnyOf($rules);
    }

    // Get a unique constraint builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function unique(
        string $table,
        string $column = 'NULL',
    ): Rules\Unique {
        return new Rules\Unique($table, $column);
    }

    // Get an exists constraint builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function exists(
        string $table,
        string $column = 'NULL',
    ): Rules\Exists {
        return new Rules\Exists($table, $column);
    }

    // Get an in rule builder instance.
    public static function in(
        RuleValues $values,
        RuleValue ...$rest
    ): Rules\In {
        return new Rules\In($values, ...$rest);
    }

    // Get a not_in rule builder instance.
    public static function notIn(
        RuleValues $values,
        RuleValue ...$rest
    ): Rules\NotIn {
        return new Rules\NotIn($values, ...$rest);
    }

    // Get an "accepted" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function accepted(): string {
        return 'accepted';
    }

    // Get an "active_url" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function activeUrl(): string {
        return 'active_url';
    }

    // Get a "base64" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function base64(): string {
        return 'base64';
    }

    // Get a "bail" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function bail(): string {
        return 'bail';
    }

    // Get a "boolean" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function boolean(bool $strict = false): string {
        return $strict ? 'boolean:strict' : 'boolean';
    }

    // Get a "declined" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function declined(): string {
        return 'declined';
    }

    // Get an "exclude" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function exclude(): string {
        return 'exclude';
    }

    // Get a "filled" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function filled(): string {
        return 'filled';
    }

    // Get a "hex_color" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function hexColor(): string {
        return 'hex_color';
    }

    // Get a "json" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function json(): string {
        return 'json';
    }

    // Get a "list" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function list(): string {
        return 'list';
    }

    // Get a "mac_address" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function macAddress(): string {
        return 'mac_address';
    }

    // Get a "missing" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function missing(): string {
        return 'missing';
    }

    // Get a "nullable" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function nullable(): string {
        return 'nullable';
    }

    // Get a "present" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function present(): string {
        return 'present';
    }

    // Get a "prohibited" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibited(): string {
        return 'prohibited';
    }

    // Get a "required" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function required(): string {
        return 'required';
    }

    // Get a "sometimes" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sometimes(): string {
        return 'sometimes';
    }

    // Get a "ulid" rule.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function ulid(): string {
        return 'ulid';
    }

    // Get an accepted_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function acceptedIf(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\AcceptedIf {
        return new Rules\AcceptedIf($anotherField, $value, ...$rest);
    }

    // Get a declined_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function declinedIf(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\DeclinedIf {
        return new Rules\DeclinedIf($anotherField, $value, ...$rest);
    }

    // Get a missing_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function missingIf(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\MissingIf {
        return new Rules\MissingIf($anotherField, $value, ...$rest);
    }

    // Get a missing_unless rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function missingUnless(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\MissingUnless {
        return new Rules\MissingUnless($anotherField, $value, ...$rest);
    }

    // Get a present_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function presentIf(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\PresentIf {
        return new Rules\PresentIf($anotherField, $value, ...$rest);
    }

    // Get a present_unless rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function presentUnless(
        string $anotherField,
        RuleValues $value,
        RuleValue ...$rest
    ): Rules\PresentUnless {
        return new Rules\PresentUnless($anotherField, $value, ...$rest);
    }

    // Get a can constraint builder instance. Laravel asks the Gate facade;
    // the gate is passed first here.
    public static function can(
        \Illuminate\Auth\Access\Gate<vec<mixed>> $gate,
        string $ability,
        mixed ...$arguments
    ): Rules\Can {
        return new Rules\Can($gate, $ability, vec($arguments));
    }

    // Get a confirmed rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function confirmed(): Rules\Confirmed {
        return new Rules\Confirmed();
    }

    // Get a current_password rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function currentPassword(): Rules\CurrentPassword {
        return new Rules\CurrentPassword();
    }

    // Get a distinct rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function distinct(): Rules\Distinct {
        return new Rules\Distinct();
    }

    // Get an exclude_with rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function excludeWith(
        string $anotherField,
    ): Rules\ExcludeWith {
        return new Rules\ExcludeWith($anotherField);
    }

    // Get an exclude_without rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function excludeWithout(
        RuleFields $anotherField,
        string ...$rest
    ): Rules\ExcludeWithout {
        return new Rules\ExcludeWithout($anotherField, ...$rest);
    }

    // Get an in_array rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function inArray(string $otherField): Rules\InArray {
        return new Rules\InArray($otherField);
    }

    // Get an in_array_keys rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function inArrayKeys(
        RuleFields $keys,
        string ...$rest
    ): Rules\InArrayKeys {
        return new Rules\InArrayKeys($keys, ...$rest);
    }

    // Get an ip rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function ip(): Rules\IpAddress {
        return new Rules\IpAddress();
    }

    // Get a missing_with rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function missingWith(
        RuleFields $fields,
        string ...$rest
    ): Rules\MissingWith {
        return new Rules\MissingWith($fields, ...$rest);
    }

    // Get a missing_with_all rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function missingWithAll(
        RuleFields $fields,
        string ...$rest
    ): Rules\MissingWithAll {
        return new Rules\MissingWithAll($fields, ...$rest);
    }

    // Get a present_with rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function presentWith(
        RuleFields $fields,
        string ...$rest
    ): Rules\PresentWith {
        return new Rules\PresentWith($fields, ...$rest);
    }

    // Get a present_with_all rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function presentWithAll(
        RuleFields $fields,
        string ...$rest
    ): Rules\PresentWithAll {
        return new Rules\PresentWithAll($fields, ...$rest);
    }

    // Get a prohibited_if_accepted rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibitedIfAccepted(
        string $field,
    ): Rules\ProhibitedIfAccepted {
        return new Rules\ProhibitedIfAccepted($field);
    }

    // Get a prohibited_if_declined rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibitedIfDeclined(
        string $field,
    ): Rules\ProhibitedIfDeclined {
        return new Rules\ProhibitedIfDeclined($field);
    }

    // Get a prohibits rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibits(
        RuleFields $fields,
        string ...$rest
    ): Rules\Prohibits {
        return new Rules\Prohibits($fields, ...$rest);
    }

    // Get a regex rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function regex(string $pattern): Rules\Regex {
        return new Rules\Regex($pattern);
    }

    // Get a not_regex rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function notRegex(string $pattern): Rules\NotRegex {
        return new Rules\NotRegex($pattern);
    }

    // Get a required_array_keys rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredArrayKeys(
        RuleFields $keys,
        string ...$rest
    ): Rules\RequiredArrayKeys {
        return new Rules\RequiredArrayKeys($keys, ...$rest);
    }

    // Get a required_if_accepted rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredIfAccepted(
        string $field,
    ): Rules\RequiredIfAccepted {
        return new Rules\RequiredIfAccepted($field);
    }

    // Get a required_if_declined rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredIfDeclined(
        string $field,
    ): Rules\RequiredIfDeclined {
        return new Rules\RequiredIfDeclined($field);
    }

    // Get a required_with rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredWith(
        RuleFields $fields,
        string ...$rest
    ): Rules\RequiredWith {
        return new Rules\RequiredWith($fields, ...$rest);
    }

    // Get a required_with_all rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredWithAll(
        RuleFields $fields,
        string ...$rest
    ): Rules\RequiredWithAll {
        return new Rules\RequiredWithAll($fields, ...$rest);
    }

    // Get a required_without rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredWithout(
        RuleFields $fields,
        string ...$rest
    ): Rules\RequiredWithout {
        return new Rules\RequiredWithout($fields, ...$rest);
    }

    // Get a required_without_all rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function requiredWithoutAll(
        RuleFields $fields,
        string ...$rest
    ): Rules\RequiredWithoutAll {
        return new Rules\RequiredWithoutAll($fields, ...$rest);
    }

    // Get a timezone rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function timezone(
        ?vec<string> $arguments = null,
    ): Rules\Timezone {
        return new Rules\Timezone($arguments);
    }

    // Get a url rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function url(): Rules\Url {
        return new Rules\Url();
    }

    // Get a uuid rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function uuid(): Rules\Uuid {
        return new Rules\Uuid();
    }

    // Get a file rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function file(): Rules\File {
        return new Rules\File();
    }

    // Get an image file rule builder instance.
    public static function imageFile(bool $allowSvg = false): Rules\ImageFile {
        return Rules\File::image($allowSvg);
    }

    // Get an enum rule builder instance.
    public static function enum<T as arraykey>(
        \HH\enumname<T> $type,
    ): Rules\Enum<T> {
        return new Rules\Enum($type);
    }

    // Get an email rule builder instance.
    public static function email(): Rules\Email {
        return new Rules\Email();
    }

    // Get a dimensions rule builder instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function dimensions(
        dict<string, Rules\DimensionsValue> $constraints = dict[],
    ): Rules\Dimensions {
        return new Rules\Dimensions($constraints);
    }

    // Get a required_if rule builder instance.
    public static function requiredIf(
        ?RuleCondition $callback,
    ): Rules\RequiredIf {
        return new Rules\RequiredIf($callback);
    }

    // Get a required_unless rule builder instance.
    public static function requiredUnless(
        ?RuleCondition $callback,
    ): Rules\RequiredUnless {
        return new Rules\RequiredUnless($callback);
    }

    // Get an exclude_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function excludeIf(RuleCondition $callback): Rules\ExcludeIf {
        return new Rules\ExcludeIf($callback);
    }

    // Get an exclude_unless rule builder instance.
    public static function excludeUnless(
        RuleCondition $callback,
    ): Rules\ExcludeUnless {
        return new Rules\ExcludeUnless($callback);
    }

    // Get a prohibited_if rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prohibitedIf(
        RuleCondition $callback,
    ): Rules\ProhibitedIf {
        return new Rules\ProhibitedIf($callback);
    }

    // Get a prohibited_unless rule builder instance.
    public static function prohibitedUnless(
        RuleCondition $callback,
    ): Rules\ProhibitedUnless {
        return new Rules\ProhibitedUnless($callback);
    }

    // Get a date rule builder instance.
    public static function date(): Rules\Date {
        return new Rules\Date();
    }

    // Get a datetime rule builder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function dateTime(): Rules\Date {
        return (new Rules\Date())->format('Y-m-d H:i:s');
    }

    // Get a string rule builder instance.
    public static function string(): Rules\StringRule {
        return new Rules\StringRule();
    }

    // Get a numeric rule builder instance.
    public static function numeric(bool $strict = false): Rules\Numeric {
        return new Rules\Numeric($strict);
    }

    // Get a contains rule builder instance.
    public static function contains(
        RuleValues $values,
        RuleValue ...$rest
    ): Rules\Contains {
        return new Rules\Contains($values, ...$rest);
    }

    // Get a doesnt_contain rule builder instance.
    public static function doesntContain(
        RuleValues $values,
        RuleValue ...$rest
    ): Rules\DoesntContain {
        return new Rules\DoesntContain($values, ...$rest);
    }

    // Compile a set of rules for an attribute. A dict of rules applies to
    // paths beneath the attribute.
    public static function compile(
        string $attribute,
        NestedRuleSet $rules,
        mixed $data = null,
    ): CompiledRules {
        $flat = dict[];
        if ($data is KeyedContainer<_, _>) {
            foreach ($data as $key => $value) {
                $flat[$key] = $value;
            }
        } else if ($data is nonnull) {
            $flat[0] = $data;
        }
        $parser = new ValidationRuleParser(Arr::undot($flat));

        if ($rules is dict<_, _>) {
            $nested = dict[];

            foreach ($rules as $key => $rule) {
                $nested[$attribute.'.'.$key] = $rule;
            }

            $rules = $nested;
        } else {
            $rules = dict[$attribute => $rules];
        }

        return $parser->explode(
            ValidationRuleParser::filterConditionalRules($rules, $flat),
        );
    }
}

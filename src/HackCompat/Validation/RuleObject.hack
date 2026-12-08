namespace HackCompat\Validation;

// Any object that may stand in a validation rule list. Laravel's rule lists
// take strings and arbitrary objects; Hack's case types allow one interface
// variant beside the closure, string and final-class variants of
// Hacklar\Rule, so Laravel's rule contracts (Rule and
// ValidationRule), the stringable rule objects (In, RequiredIf, ...) and
// ConditionalRules all extend this marker. The Validator turns each into
// Check values through ValidationRuleParser.
interface RuleObject {}

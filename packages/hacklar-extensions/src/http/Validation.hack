namespace Hacklar;

case type Rule = \Hacklar\ValidationRule
    | \HackCompat\Validation\Check
    | (function(mixed): ?string)
    | string
    | \HackCompat\Validation\RuleObject;

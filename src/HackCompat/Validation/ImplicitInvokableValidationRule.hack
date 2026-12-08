namespace HackCompat\Validation;

// The implicit InvokableValidationRule, a named class in place of the
// anonymous class Laravel's InvokableValidationRule::make() returns.
final class ImplicitInvokableValidationRule
    extends \Illuminate\Validation\InvokableValidationRule
    implements \Illuminate\Contracts\Validation\ImplicitRule {
    public function __construct(
        \Illuminate\Contracts\Validation\ValidationRule $invokable,
    ) {
        parent::__construct($invokable);
    }
}

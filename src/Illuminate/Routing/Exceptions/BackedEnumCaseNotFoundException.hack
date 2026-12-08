namespace Illuminate\Routing\Exceptions;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class BackedEnumCaseNotFoundException extends \RuntimeException {
    public function __construct(string $backedEnumClass, string $case) {
        parent::__construct(
            'Case ['.$case.'] not found on Backed Enum ['.$backedEnumClass.'].',
        );
    }
}

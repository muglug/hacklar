namespace Illuminate\Routing\Exceptions;

final class BackedEnumCaseNotFoundException extends \RuntimeException {
    public function __construct(string $backedEnumClass, string $case) {
        parent::__construct(
            'Case ['.$case.'] not found on Backed Enum ['.$backedEnumClass.'].',
        );
    }
}

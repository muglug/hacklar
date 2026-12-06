namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str};
final class ValidationException extends \RuntimeException {
    public function __construct(public dict<string, vec<string>> $errors) {
        parent::__construct('The submitted data is invalid');
    }
}

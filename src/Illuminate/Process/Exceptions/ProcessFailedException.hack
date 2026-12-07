namespace Illuminate\Process\Exceptions;

final class ProcessFailedException extends \RuntimeException {
    public function __construct(
        public \Illuminate\Contracts\Process\ProcessResult $result,
    ) {
        $error = 'The command "'.
            $result->command().
            "\" failed.\n\nExit Code: ".
            (string)($result->exitCode() ?? '');
        if (!self::empty($result->output()))
            $error .= "\n\nOutput:\n================\n".$result->output();
        if (!self::empty($result->errorOutput()))
            $error .=
                "\n\nError Output:\n================\n".$result->errorOutput();
        parent::__construct($error, $result->exitCode() ?? 1);
    }

    // PHP's empty() on a string.
    private static function empty(string $value): bool {
        return $value === '' || $value === '0';
    }
}

namespace HackCompat\Testing;

/**
 * PHPUnit's Constraint, for Assert::assertThat(): matches() decides,
 * and a failure reads "Failed asserting that <failureDescription>.".
 */
abstract class Constraint {
    abstract public function toString(): string;

    abstract protected function matches(mixed $other): bool;

    // Whether $other matches, or a failure when $returnResult is false.
    public function evaluate(
        mixed $other,
        string $description = '',
        bool $returnResult = false,
    ): ?bool {
        $result = $this->matches($other);
        if ($returnResult) return $result;
        if (!$result) $this->fail($other, $description);
        return null;
    }

    protected function fail(mixed $other, string $description): noreturn {
        $message =
            'Failed asserting that '.$this->failureDescription($other).'.';
        $extra = $this->additionalFailureDescription($other);
        if ($extra !== '') $message .= "\n".$extra;
        Assert::fail(
            $description === '' ? $message : $description."\n".$message,
        );
    }

    protected function failureDescription(mixed $other): string {
        return Assert::export($other).' '.$this->toString();
    }

    protected function additionalFailureDescription(mixed $_other): string {
        return '';
    }
}

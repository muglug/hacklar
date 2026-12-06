namespace Lara;
type WorkflowTokenValue<T> = shape('value' => T);

/* HAKANA_IGNORE[InterfaceSingleImplementor] A generic wait uses an already reified decoder. */
interface WorkflowTokenDecoder<T> {
    public function name(): string;
    public function decode(string $json): T;
}

final class TypedWorkflowToken<<<__Enforceable>> reify T>
    implements \JsonSerializable, \Lara\WorkflowTokenDecoder<T> {
    public function __construct(private string $name) {
        invariant($name !== '', 'A workflow token is required');
    }

    public function name(): string {
        return $this->name;
    }

    public function jsonSerialize(): string {
        return $this->name;
    }

    public function encode(T $value): string {
        $error = null;
        $json = \json_encode_with_error(
            $value,
            inout $error,
            \JSON_PRESERVE_ZERO_FRACTION,
        );
        if ($error is nonnull || !($json is string))
            throw new \InvalidArgumentException(
                'Cannot encode workflow token JSON',
            );
        try {
            $this->decode($json);
        } catch (\Lara\PermanentStepFailure $failure) {
            throw new \InvalidArgumentException(
                'Workflow token payload must round-trip through JSON',
                0,
                $failure,
            );
        }
        return $json;
    }

    public function decode(string $json): T {
        try {
            return \Lara\WorkflowJson::decode($json) as T;
        } catch (\InvalidArgumentException $_) {
            throw
                new \Lara\PermanentStepFailure('Malformed workflow token JSON');
        } catch (\TypeAssertionException $_) {
            throw new \Lara\PermanentStepFailure(
                'Workflow token JSON has the wrong type',
            );
        }
    }

    public function resume(
        \Lara\JobQueue $jobs,
        T $value,
        ?string $requestKey = null,
        ?string $expectedOwner = null,
        ?\Lara\Transaction $tx = null,
    ): Awaitable<\Lara\WorkflowTokenResume> {
        return $jobs->resumeWorkflow(
            $this->name,
            $this->encode($value),
            $requestKey,
            $expectedOwner,
            $tx,
        );
    }
}

final class TypedWorkflowTokenInbox<T> {
    public function __construct(
        private \Lara\WorkflowToken $inbox,
        private \Lara\WorkflowTokenDecoder<T> $token,
    ) {}

    public async function next(): Awaitable<T> {
        return $this->token->decode(await $this->inbox->next());
    }

    public async function nextWithin(
        int $seconds,
    ): Awaitable<?\Lara\WorkflowTokenValue<T>> {
        $payload = await $this->inbox->nextWithin($seconds);
        return $payload is null
            ? null
            : shape('value' => $this->token->decode($payload));
    }
}

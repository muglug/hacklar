namespace Laravel\Workflow;

type WorkflowTokenValue<T> = shape('value' => T);

final class TypedWorkflowTokenInbox<T> {
    public function __construct(
        private \Laravel\Workflow\WorkflowToken $inbox,
        private \Laravel\Workflow\WorkflowTokenDecoder<T> $token,
    ) {}

    public async function next(): Awaitable<T> {
        return $this->token->decode(await $this->inbox->next());
    }

    public async function nextWithin(
        int $seconds,
    ): Awaitable<?\Laravel\Workflow\WorkflowTokenValue<T>> {
        $payload = await $this->inbox->nextWithin($seconds);
        return $payload is null
            ? null
            : shape('value' => $this->token->decode($payload));
    }
}

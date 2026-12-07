namespace Laravel\Workflow;

/* HAKANA_IGNORE[InterfaceSingleImplementor] A generic wait uses an already reified decoder. */
interface WorkflowTokenDecoder<T> {
    public function name(): string;
    public function decode(string $json): T;
}

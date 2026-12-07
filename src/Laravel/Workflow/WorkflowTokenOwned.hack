namespace Laravel\Workflow;

final class WorkflowTokenOwned extends \RuntimeException {
    public function __construct(public string $ownerId) {
        parent::__construct('Workflow token is owned by run '.$ownerId);
    }
}

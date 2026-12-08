namespace Hacklar;

final class JobGroupPlan {
    public function __construct(
        public \Hacklar\JobGroupMode $mode,
        public vec<\Hacklar\GroupStep> $steps,
        public ?\Hacklar\GroupEntry $onComplete = null,
        public \Hacklar\JobGroupOptions $options = shape(),
    ) {}
}

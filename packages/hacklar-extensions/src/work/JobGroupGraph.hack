namespace Lara;

use namespace HH\Lib\Vec;
type GroupStep =
    shape(?'job' => \Lara\GroupEntry, ?'group' => \Lara\JobGroupPlan);

final class JobGroupPlan {
    public function __construct(
        public \Lara\JobGroupMode $mode,
        public vec<\Lara\GroupStep> $steps,
        public ?\Lara\GroupEntry $onComplete = null,
        public \Lara\JobGroupOptions $options = shape(),
    ) {}
}

abstract final class JobGroupGraph {
    const int MAX_DEPTH = 32;

    public static function normalize(
        \Lara\JobGroupPlan $plan,
        int $depth = 1,
    ): \Lara\JobGroupPlan {
        return self::normalizeAt($plan, $depth);
    }

    private static function normalizeAt(
        \Lara\JobGroupPlan $plan,
        int $depth,
    ): \Lara\JobGroupPlan {
        invariant($depth <= self::MAX_DEPTH, 'Job group nesting is too deep');
        invariant(
            !($plan->options['allow_failures'] ?? false) ||
                $plan->mode === \Lara\JobGroupMode::BATCH,
            'Only batches can allow failures',
        );
        $steps = vec[];
        foreach ($plan->steps as $step) {
            $job = $step['job'] ?? null;
            $group = $step['group'] ?? null;
            invariant(
                ($job is null) !== ($group is null),
                'A job group step must contain exactly one job or group',
            );
            if ($group is null) {
                $steps[] = shape('job' => $job as nonnull);
            } else {
                invariant(
                    $group->mode !== $plan->mode,
                    'Nested chains belong in batches and nested batches belong in chains',
                );
                $child = self::normalizeAt($group, $depth + 1);
                if ($child->steps !== vec[])
                    $steps[] = shape('group' => $child);
            }
        }
        return new \Lara\JobGroupPlan(
            $plan->mode,
            $steps,
            $plan->onComplete,
            $plan->options,
        );
    }

    public static async function lockRoot(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<?string> {
        // A node's root is fixed once it joins a graph. A flat group can only
        // become its own root, which is locked when its row is locked anyway.
        $node =
            \Lara\Sql::raw('SELECT graph_root FROM lara_job_groups WHERE id = ')
                ->then(\Lara\Sql::value($id));
        $row = (await $tx->execute($node))['rows'][0] ?? null;
        $root = ($row['graph_root'] ?? null) as ?string;
        if ($root is null) return null;
        $query = \Lara\Sql::raw('SELECT id FROM lara_job_groups WHERE id = ')
            ->then(\Lara\Sql::value($root));
        $rows = (await $tx->execute(self::current($tx, $query)))['rows'];
        return $rows === vec[] ? null : $root;
    }

    public static function current(
        \Lara\Executor $db,
        \Lara\Sql $query,
    ): \Lara\Sql {
        // A worker can establish a MySQL read view before waiting for the root
        // lock. Use current reads for mutable state after it acquires the lock.
        return
            $db is \Lara\Transaction && $db->dialect() === \Lara\Dialect::MYSQL
                ? $query->then(\Lara\Sql::raw(' FOR UPDATE'))
                : $query;
    }

    public static async function descendants(
        \Lara\Executor $db,
        string $id,
    ): Awaitable<vec<string>> {
        $result = vec[];
        $parents = vec[$id];
        for (
            $depth = 1;
            $parents !== vec[] && $depth < self::MAX_DEPTH;
            $depth++
        ) {
            $children = vec[];
            foreach (Vec\chunk($parents, 300) as $chunk) {
                $query = \Lara\Sql::raw('SELECT id FROM lara_job_groups WHERE ')
                    ->then(\Lara\Sql::inList('graph_parent', $chunk));
                $rows = (
                    await $db->execute(self::current($db, $query))
                )['rows'];
                foreach ($rows as $row)
                    $children[] = ($row['id'] ?? null) as string;
            }
            $parents = Vec\sort($children);
            foreach ($parents as $child)
                $result[] = $child;
        }
        return $result;
    }

    public static function visibleItems(string $id): \Lara\Sql {
        $group = \Lara\Sql::value($id);
        // A batch owns each job in its branch chains. A batch reached by one
        // of those chains occupies one slot, and owns its internal jobs separately.
        return \Lara\Sql::raw(
            ' FROM lara_job_items i JOIN lara_job_groups owner_group ON owner_group.id = i.group_id WHERE (owner_group.id = ',
        )->then($group)
            ->then(\Lara\Sql::raw(' OR owner_group.graph_batch = '))
            ->then($group)
            ->then(\Lara\Sql::raw(
                ') AND i.graph_callback IS NULL AND (i.child_group_id IS NULL OR owner_group.mode = ',
            ))
            ->then(\Lara\Sql::value(\Lara\JobGroupMode::CHAIN))
            ->then(\Lara\Sql::raw(')'));
    }
}

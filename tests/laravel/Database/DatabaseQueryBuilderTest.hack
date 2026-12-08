namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\{Comparison, Dialect, Direction, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Database\Aggregate;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Query\Grammars\{
    MariaDbGrammar,
    MySqlGrammar,
    SQLiteGrammar,
};

/**
 * Port of the parts of laravel/framework tests/Database/DatabaseQueryBuilderTest.php
 * that cover selects, joins, unions, from clauses, inserts, updateOrInsert,
 * aggregates, locks and bindings.
 *
 * Hack-forced differences:
 * - Laravel's builder takes table and column strings and the tests use
 *   tables such as "contacts" and "photos". The typed builder takes the
 *   generated models' column labels, so the cases run on the users and
 *   posts models; joins take the joined table's query and a JoinClause
 *   callback, and *Where joins compare a joined column with a value.
 * - The builders run on a recording executor of the chosen dialect
 *   instead of connection doubles, so writes are checked by the SQL they
 *   execute. Each query starts from every column of its table rather than
 *   "*", writes keywords in upper case, and writes "WHERE 1 = 1" without
 *   conditions.
 * - Joins compile when they are added, so a straight join on SQLite throws
 *   from straightJoin() rather than from toSql(), and where clauses added
 *   before a join stay unqualified.
 * - Subqueries are typed queries, so the cases for invalid subqueries
 *   (arrays, strings) cannot be written.
 * - updateOrInsert() is checked by the statements it runs rather than with
 *   a partial mock.
 *
 * Left out:
 * - PostgreSQL and SQL Server cases and table prefixes: neither engine
 *   nor prefixes are supported.
 * - insertOrIgnoreReturning() on PostgreSQL, the "records modified" flag
 *   and its cases with multiple unique-by spellings beyond the ones below.
 * - Laravel's select() with aliased string keys and Raw values: aliases go
 *   through selectSub(), selectExpression() and selectRaw().
 * - The rest of the file, which covers methods ported elsewhere or not yet.
 */
final class DatabaseQueryBuilderTest extends TestCase {
    const string USERS =
        'SELECT `id`, `name`, `email`, `bio`, `score` FROM `users`';
    const string QUALIFIED_USERS =
        'SELECT `users`.`id`, `users`.`name`, `users`.`email`, `users`.`bio`, `users`.`score` FROM `users`';

    public function testBasicSelect(): void {
        $builder = self::users();
        self::assertSame(self::USERS.' WHERE 1 = 1', $builder->toSql()->text());

        $builder = self::users()->select(#id, #name);
        self::assertSame(
            'SELECT `id`, `name` FROM `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testAddingSelects(): void {
        $builder = self::users()->select(#id)
            ->addSelect(#name, #email)
            ->addSelect(#name);
        self::assertSame(
            'SELECT `id`, `name`, `email` FROM `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testSelect(): void {
        // select() with no columns selects them all again.
        $builder = self::users()->select(#id)->select();
        self::assertSame(self::USERS.' WHERE 1 = 1', $builder->toSql()->text());
    }

    public function testSubSelect(): void {
        $builder = self::users()->select(#id, #name)->where(#name, 'val');
        $builder->selectSub(
            self::posts()->select(#title)->where(#title, 'subval'),
            'sub',
        );
        self::assertSame(
            'SELECT `id`, `name`, (SELECT `title` FROM `posts` WHERE `title` = ?) AS `sub` FROM `users` WHERE `name` = ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['subval', 'val'], $builder->getBindings());
    }

    public function testSubSelectResetBindings(): void {
        $builder = self::users()->selectSub(
            self::posts()->select(#title)->where(#title, 'subval'),
            'sub',
        );
        self::assertSame(
            'SELECT (SELECT `title` FROM `posts` WHERE `title` = ?) AS `sub` FROM `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['subval'], $builder->getBindings());

        $builder->select();
        self::assertSame(self::USERS.' WHERE 1 = 1', $builder->toSql()->text());
        self::assertSame(vec[], $builder->getBindings());
    }

    public function testSelectExpression(): void {
        $builder = self::users()
            ->selectExpression(new Expression(Sql::raw('1 + 1')), 'expr')
            ->selectExpression(self::users()->raw(Sql::raw('2 + 2')), 'expr2');
        self::assertSame(
            'SELECT (1 + 1) AS `expr`, (2 + 2) AS `expr2` FROM `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testRawExpressionsInSelect(): void {
        $builder = self::users()->selectRaw(
            Sql::raw('substr(')->then(Sql::identifier('name'))
                ->then(Sql::raw(', 1, '))
                ->then(Sql::value(3))
                ->then(Sql::raw(') AS short')),
        );
        self::assertSame(
            'SELECT substr(`name`, 1, ?) AS short FROM `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[3], $builder->getBindings());
    }

    public function testBasicJoins(): void {
        $builder = self::users()->join(
            self::posts(),
            $join ==> $join->on(#id, #user_id),
        );
        self::assertSame(
            self::QUALIFIED_USERS.
            ' INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(self::posts(), $join ==> $join->on(#id, #user_id))
            ->leftJoin(
                self::posts()->from('p2'),
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` LEFT JOIN `posts` AS `p2` ON `users`.`id` = `p2`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->leftJoinWhere(self::posts(), #title, 'bar')
            ->joinWhere(self::posts()->from('p2'), #title, 'foo');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` LEFT JOIN `posts` ON `posts`.`title` = ? INNER JOIN `posts` AS `p2` ON `p2`.`title` = ? WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['bar', 'foo'], $builder->getBindings());

        $builder = self::users()->select(#id)
            ->rightJoin(self::posts(), $join ==> $join->on(#id, #user_id))
            ->rightJoinWhere(self::posts()->from('p2'), #id, 5);
        self::assertSame(
            'SELECT `users`.`id` FROM `users` RIGHT JOIN `posts` ON `users`.`id` = `posts`.`user_id` RIGHT JOIN `posts` AS `p2` ON `p2`.`id` = ? WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testCrossJoins(): void {
        $builder = self::users()->select(#id)->crossJoin(self::posts());
        self::assertSame(
            'SELECT `users`.`id` FROM `users` CROSS JOIN `posts` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(self::posts(), $join ==> $join->on(#id, #user_id), 'cross');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` CROSS JOIN `posts` ON `users`.`id` = `posts`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->crossJoin(self::posts(), $join ==> $join->on(#id, #user_id));
        self::assertSame(
            'SELECT `users`.`id` FROM `users` CROSS JOIN `posts` ON `users`.`id` = `posts`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testCrossJoinSubs(): void {
        $builder = self::users()
            ->selectRaw(Sql::raw('(score / overall.total) * 100 AS percent'))
            ->crossJoinSub(
                self::users()->selectRaw(Sql::raw('SUM(score) AS total')),
                'overall',
            );
        self::assertSame(
            'SELECT (score / overall.total) * 100 AS percent FROM `users` CROSS JOIN (SELECT SUM(score) AS total FROM `users` WHERE 1 = 1) AS `overall` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testComplexJoin(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)->orOn(#score, #id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `users`.`score` = `posts`.`id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->where(#title, 'foo')->orWhere(#title, 'bar'),
            );
        $expected =
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `posts`.`title` = ? OR `posts`.`title` = ? WHERE 1 = 1';
        self::assertSame($expected, $builder->toSql()->text());
        self::assertSame(vec['foo', 'bar'], $builder->getBindings());

        // Run the assertions again
        self::assertSame($expected, $builder->toSql()->text());
        self::assertSame(vec['foo', 'bar'], $builder->getBindings());
    }

    public function testJoinWhereNull(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)->whereNull(#rating),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND `posts`.`rating` IS NULL WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)->orWhereNull(#rating),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `posts`.`rating` IS NULL WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testJoinWhereNotNull(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)->whereNotNull(#rating),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND `posts`.`rating` IS NOT NULL WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)->orWhereNotNull(#rating),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `posts`.`rating` IS NOT NULL WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testJoinWhereIn(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==>
                    $join->on(#id, #user_id)->whereIn(#title, vec['a', 'b']),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND `posts`.`title` IN (?, ?) WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['a', 'b'], $builder->getBindings());

        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==>
                    $join->on(#id, #user_id)->orWhereIn(#title, vec['a', 'b']),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `posts`.`title` IN (?, ?) WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testJoinWhereNotIn(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==>
                    $join->on(#id, #user_id)->whereNotIn(#title, vec['a', 'b']),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND `posts`.`title` NOT IN (?, ?) WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)
                    ->orWhereNotIn(#title, vec['a', 'b']),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `posts`.`title` NOT IN (?, ?) WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testJoinsWithNestedConditions(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $join ==> $join->on(#id, #user_id)
                    ->whereNested(
                        $nested ==>
                            $nested->where(#title, 'a')->orWhere(#title, 'b'),
                    ),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND (`posts`.`title` = ? OR `posts`.`title` = ?) WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['a', 'b'], $builder->getBindings());
    }

    public function testJoinSub(): void {
        $builder = self::users()->select(#id)
            ->joinSub(self::posts(), 'sub', $join ==> $join->on(#id, #user_id));
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN (SELECT `id`, `user_id`, `title`, `rating`, `metadata` FROM `posts` WHERE 1 = 1) AS `sub` ON `users`.`id` = `sub`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $sub1 = self::posts()->where(#title, 'foo');
        $sub2 = self::posts()->where(#title, 'bar');
        $builder = self::users()->select(#id)
            ->joinSub($sub1, 'sub1', $join ==> $join->where(#id, 1))
            ->joinSub($sub2, 'sub2', $join ==> $join->on(#id, #user_id));
        self::assertSame(
            'SELECT `users`.`id` FROM `users` '.
            'INNER JOIN (SELECT `id`, `user_id`, `title`, `rating`, `metadata` FROM `posts` WHERE `title` = ?) AS `sub1` ON `sub1`.`id` = ? '.
            'INNER JOIN (SELECT `id`, `user_id`, `title`, `rating`, `metadata` FROM `posts` WHERE `title` = ?) AS `sub2` ON `users`.`id` = `sub2`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(
            vec['foo', 1, 'bar'],
            $builder->getRawBindings()['join'] ?? null,
        );
    }

    public function testLeftJoinSub(): void {
        $builder = self::users()->select(#id)
            ->leftJoinSub(
                self::posts()->select(#user_id),
                'sub',
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` LEFT JOIN (SELECT `user_id` FROM `posts` WHERE 1 = 1) AS `sub` ON `users`.`id` = `sub`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testRightJoinSub(): void {
        $builder = self::users()->select(#id)
            ->rightJoinSub(
                self::posts()->select(#user_id),
                'sub',
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` RIGHT JOIN (SELECT `user_id` FROM `posts` WHERE 1 = 1) AS `sub` ON `users`.`id` = `sub`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testStraightJoin(): void {
        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->straightJoin(
                self::posts(Dialect::MYSQL),
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` STRAIGHT_JOIN `posts` ON `users`.`id` = `posts`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->straightJoinWhere(self::posts(Dialect::MYSQL), #title, 'bar')
            ->joinWhere(self::posts(Dialect::MYSQL)->from('p2'), #title, 'foo');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` STRAIGHT_JOIN `posts` ON `posts`.`title` = ? INNER JOIN `posts` AS `p2` ON `p2`.`title` = ? WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['bar', 'foo'], $builder->getBindings());
    }

    public function testStraightJoinNoSupport(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::users()->straightJoin(
                self::posts(),
                $join ==> $join->on(#id, #user_id),
            ),
            'This database engine does not support straight joins.',
        );
    }

    public function testStraightJoinSub(): void {
        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->straightJoinSub(
                self::posts(Dialect::MYSQL)->select(#user_id),
                'sub',
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` STRAIGHT_JOIN (SELECT `user_id` FROM `posts` WHERE 1 = 1) AS `sub` ON `users`.`id` = `sub`.`user_id` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testStraightJoinSubNoSupport(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::users()->straightJoinSub(
                self::posts(),
                'sub',
                $join ==> $join->on(#id, #user_id),
            ),
        );
    }

    public function testJoinLateral(): void {
        $sub = self::correlatedPosts(Dialect::MYSQL);
        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->joinLateral($sub, 'sub');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN LATERAL (SELECT `title` FROM `posts` WHERE `posts`.`user_id` = `users`.`id`) AS `sub` ON TRUE WHERE 1 = 1',
            $builder->toSql()->text(),
        );

        $sub1 = self::correlatedPosts(Dialect::MYSQL)->where(#title, 'foo');
        $sub2 = self::correlatedPosts(Dialect::MYSQL)->where(#title, 'bar');
        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->joinLateral($sub1, 'sub1')
            ->joinLateral($sub2, 'sub2');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` '.
            'INNER JOIN LATERAL (SELECT `title` FROM `posts` WHERE `posts`.`user_id` = `users`.`id` AND `title` = ?) AS `sub1` ON TRUE '.
            'INNER JOIN LATERAL (SELECT `title` FROM `posts` WHERE `posts`.`user_id` = `users`.`id` AND `title` = ?) AS `sub2` ON TRUE WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(
            vec['foo', 'bar'],
            $builder->getRawBindings()['join'] ?? null,
        );
    }

    public function testJoinLateralMariaDb(): void {
        $join = new \Illuminate\Database\Query\JoinLateralClause(
            self::users(Dialect::MYSQL),
            'inner',
            Sql::raw('(SELECT 1) AS `sub`'),
            self::posts(Dialect::MYSQL),
            'sub',
        );
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new MariaDbGrammar())->compileJoin($join),
            'This database engine does not support lateral joins.',
        );
    }

    public function testJoinLateralSQLite(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::users()->joinLateral(self::correlatedPosts(), 'sub'),
            'This database engine does not support lateral joins.',
        );
    }

    public function testLeftJoinLateral(): void {
        $builder = self::users(Dialect::MYSQL)->select(#id)
            ->leftJoinLateral(self::correlatedPosts(Dialect::MYSQL), 'sub');
        self::assertSame(
            'SELECT `users`.`id` FROM `users` LEFT JOIN LATERAL (SELECT `title` FROM `posts` WHERE `posts`.`user_id` = `users`.`id`) AS `sub` ON TRUE WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    // Added: joined queries qualify this table's columns in the clauses
    // added after the join, and a from() alias allows a self-join.
    public function testJoinQualifiesColumns(): void {
        $builder = self::users()->from('u')
            ->select(#name)
            ->join(
                self::users()->from('friend'),
                $join ==> $join->on(#score, #score)
                    ->whereRaw(Sql::raw('`u`.`id` <> `friend`.`id`')),
            )
            ->where(#id, 1)
            ->whereIn(#score, vec[1, 2])
            ->orderBy(#name);
        self::assertSame(
            'SELECT `u`.`name` FROM `users` AS `u` INNER JOIN `users` AS `friend` ON `u`.`score` = `friend`.`score` AND `u`.`id` <> `friend`.`id` WHERE `u`.`id` = ? AND `u`.`score` IN (?, ?) ORDER BY `u`.`name` ASC',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 1, 2], $builder->getBindings());
    }

    public function testUnions(): void {
        $builder = self::users()->select(#name)->where(#id, 1);
        $builder->union(self::users()->select(#name)->where(#id, 2));
        self::assertSame(
            'SELECT * FROM (SELECT `name` FROM `users` WHERE `id` = ?) UNION SELECT * FROM (SELECT `name` FROM `users` WHERE `id` = ?)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());

        $builder = self::users(Dialect::MYSQL)->select(#name)->where(#id, 1);
        $builder->union(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 2),
        );
        self::assertSame(
            '(SELECT `name` FROM `users` WHERE `id` = ?) UNION (SELECT `name` FROM `users` WHERE `id` = ?)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());

        $union = self::posts(Dialect::MYSQL)->select(#title)
            ->where(#id, 11)
            ->where(#user_id, 2);
        $builder = self::posts(Dialect::MYSQL)->select(#title)
            ->where(#id, 10)
            ->where(#user_id, 1)
            ->union($union)
            ->orderBy(#title)
            ->limit(10);
        self::assertSame(
            '(SELECT `title` FROM `posts` WHERE `id` = ? AND `user_id` = ?) UNION (SELECT `title` FROM `posts` WHERE `id` = ? AND `user_id` = ?) ORDER BY `title` ASC LIMIT ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[10, 1, 11, 2, 10], $builder->getBindings());
    }

    public function testUnionAlls(): void {
        $builder = self::users(Dialect::MYSQL)->select(#name)->where(#id, 1);
        $builder->unionAll(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 2),
        );
        self::assertSame(
            '(SELECT `name` FROM `users` WHERE `id` = ?) UNION ALL (SELECT `name` FROM `users` WHERE `id` = ?)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());
    }

    public function testMultipleUnions(): void {
        $builder = self::users(Dialect::MYSQL)->select(#name)->where(#id, 1);
        $builder->union(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 2),
        );
        $builder->union(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 3),
        );
        self::assertSame(
            '(SELECT `name` FROM `users` WHERE `id` = ?) UNION (SELECT `name` FROM `users` WHERE `id` = ?) UNION (SELECT `name` FROM `users` WHERE `id` = ?)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2, 3], $builder->getBindings());
    }

    public function testMultipleUnionAlls(): void {
        $builder = self::users(Dialect::MYSQL)->select(#name)->where(#id, 1);
        $builder->unionAll(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 2),
        );
        $builder->unionAll(
            self::users(Dialect::MYSQL)->select(#name)->where(#id, 3),
        );
        self::assertSame(
            '(SELECT `name` FROM `users` WHERE `id` = ?) UNION ALL (SELECT `name` FROM `users` WHERE `id` = ?) UNION ALL (SELECT `name` FROM `users` WHERE `id` = ?)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2, 3], $builder->getBindings());
    }

    public function testUnionOrderBys(): void {
        $builder = self::users()->select(#id)->where(#id, 1);
        $builder->union(self::users()->select(#id)->where(#id, 2));
        $builder->orderBy(#id, Direction::DESC);
        self::assertSame(
            'SELECT * FROM (SELECT `id` FROM `users` WHERE `id` = ?) UNION SELECT * FROM (SELECT `id` FROM `users` WHERE `id` = ?) ORDER BY `id` DESC',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());
    }

    public function testUnionLimitsAndOffsets(): void {
        $builder = self::users(Dialect::MYSQL)->select(#id);
        $builder->union(self::posts(Dialect::MYSQL)->select(#id));
        $builder->offset(5)->take(10);
        self::assertSame(
            '(SELECT `id` FROM `users` WHERE 1 = 1) UNION (SELECT `id` FROM `posts` WHERE 1 = 1) LIMIT ? OFFSET ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[10, 5], $builder->getBindings());

        $builder = self::users(Dialect::MYSQL)->select(#id)->take(11);
        $builder->union(self::posts(Dialect::MYSQL)->select(#id)->take(22));
        $builder->offset(5)->take(10);
        self::assertSame(
            '(SELECT `id` FROM `users` WHERE 1 = 1 LIMIT ?) UNION (SELECT `id` FROM `posts` WHERE 1 = 1 LIMIT ?) LIMIT ? OFFSET ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[11, 22, 10, 5], $builder->getBindings());
    }

    public function testUnionWithJoin(): void {
        $builder = self::users(Dialect::MYSQL)->select(#id);
        $builder->union(
            self::posts(Dialect::MYSQL)->select(#id)
                ->join(
                    self::users(Dialect::MYSQL),
                    $join ==> $join->on(#user_id, #id)->where(#score, 1),
                ),
        );
        self::assertSame(
            '(SELECT `id` FROM `users` WHERE 1 = 1) UNION (SELECT `posts`.`id` FROM `posts` INNER JOIN `users` ON `posts`.`user_id` = `users`.`id` AND `users`.`score` = ? WHERE 1 = 1)',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[1], $builder->getBindings());
    }

    public async function testUnionAggregate(): Awaitable<void> {
        $db =
            new RecordingExecutor(Dialect::MYSQL, vec[dict['stat_value' => 2]]);
        $count = await Models\Users::query($db)->select(#id)
            ->union(Models\Posts::query($db)->select(#id))
            ->count();
        self::assertSame(2, $count);
        self::assertSame(
            'SELECT COUNT(*) AS stat_value FROM ((SELECT `id` FROM `users` WHERE 1 = 1) UNION (SELECT `id` FROM `posts` WHERE 1 = 1)) AS `temp_table`',
            $db->statements[0],
        );

        $db = new RecordingExecutor(
            Dialect::SQLITE,
            vec[dict['stat_value' => 2]],
        );
        await Models\Users::query($db)->select(#id)
            ->union(Models\Posts::query($db)->select(#id))
            ->count();
        self::assertSame(
            'SELECT COUNT(*) AS stat_value FROM (SELECT * FROM (SELECT `id` FROM `users` WHERE 1 = 1) UNION SELECT * FROM (SELECT `id` FROM `posts` WHERE 1 = 1)) AS `temp_table`',
            $db->statements[0],
        );
    }

    public async function testAggregateFunctions(): Awaitable<void> {
        $db = new RecordingExecutor(
            Dialect::SQLITE,
            vec[dict['stat_value' => 1]],
        );
        self::assertSame(
            1,
            await Models\Users::query($db)->aggregate(Aggregate::Max, #id),
        );
        self::assertSame(
            'SELECT MAX(`id`) AS stat_value FROM `users` WHERE 1 = 1',
            $db->statements[0],
        );

        $db = new RecordingExecutor(
            Dialect::SQLITE,
            vec[dict['stat_value' => 3]],
        );
        await Models\Users::query($db)->distinct()
            ->aggregate(Aggregate::Count, #name);
        self::assertSame(
            'SELECT COUNT(DISTINCT `name`) AS stat_value FROM `users` WHERE 1 = 1',
            $db->statements[0],
        );

        $db = new RecordingExecutor(
            Dialect::SQLITE,
            vec[dict['stat_value' => 3]],
        );
        await Models\Users::query($db)->aggregate(Aggregate::Count);
        self::assertSame(
            'SELECT COUNT(*) AS stat_value FROM `users` WHERE 1 = 1',
            $db->statements[0],
        );
    }

    // Added: numericAggregate() reads text results as numbers, as Laravel's
    // does for drivers that return strings.
    public async function testNumericAggregate(): Awaitable<void> {
        foreach (
            vec[
                tuple(null, 0),
                tuple('0', 0),
                tuple('12', 12),
                tuple('1.5', 1.5),
                tuple(7, 7),
                tuple(2.5, 2.5),
            ] as list($raw, $expected)
        ) {
            $db = new RecordingExecutor(
                Dialect::SQLITE,
                vec[dict['stat_value' => $raw]],
            );
            self::assertSame(
                $expected,
                await Models\Users::query($db)
                    ->numericAggregate(Aggregate::Sum, #score),
            );
        }
    }

    public function testFrom(): void {
        $builder = self::users()->fromSub(self::users()->select(#id), 'u');
        self::assertSame(
            self::USERS.' WHERE 1 = 1',
            self::users()->from()->toSql()->text(),
        );
        self::assertSame(
            'SELECT `id`, `name`, `email`, `bio`, `score` FROM (SELECT `id` FROM `users` WHERE 1 = 1) AS `u` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
        self::assertSame(
            'SELECT `id`, `name`, `email`, `bio`, `score` FROM `users` AS `u` WHERE 1 = 1',
            self::users()->from('u')->toSql()->text(),
        );
    }

    public function testFromSub(): void {
        $builder = self::users()->select(#score)
            ->fromSub(
                self::users()
                    ->selectRaw(Sql::raw('max(score) AS score'))
                    ->where(#name, '1'),
                'sessions',
            )
            ->where(#score, 10, Comparison::LT);
        self::assertSame(
            'SELECT `score` FROM (SELECT max(score) AS score FROM `users` WHERE `name` = ?) AS `sessions` WHERE `score` < ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['1', 10], $builder->getBindings());
        self::assertSame(vec['1'], $builder->getRawBindings()['from'] ?? null);
    }

    public function testFromRaw(): void {
        $builder = self::users()->select(#score)
            ->fromRaw(
                Sql::raw('(SELECT max(score) AS score FROM users) AS `users`'),
            );
        self::assertSame(
            'SELECT `score` FROM (SELECT max(score) AS score FROM users) AS `users` WHERE 1 = 1',
            $builder->toSql()->text(),
        );
    }

    public function testFromRawWithWhereOnTheMainQuery(): void {
        $builder = self::users()->select(#score)
            ->fromRaw(
                Sql::raw('(SELECT max(score) AS score FROM users) AS `users`'),
            )
            ->where(#score, 15, Comparison::GT);
        self::assertSame(
            'SELECT `score` FROM (SELECT max(score) AS score FROM users) AS `users` WHERE `score` > ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec[15], $builder->getBindings());
    }

    public async function testInsertMethod(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE);
        self::assertTrue(await Models\Users::query($db)->insert(vec[
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
        ]));
        self::assertSame(
            'INSERT INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?)',
            $db->statements[0],
        );
        self::assertSame(vec[1, 'a', 'foo'], $db->bindings[0]);
    }

    public async function testInsertUsingMethod(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[], 1);
        $result = await Models\Posts::query($db)->insertUsing(
            vec[Models\PostsFields::title],
            Models\Users::query($db)->select(#name)->where(#id, 5),
        );
        self::assertSame(1, $result);
        self::assertSame(
            'INSERT INTO `posts` (`title`) SELECT `name` FROM `users` WHERE `id` = ?',
            $db->statements[0],
        );
        self::assertSame(vec[5], $db->bindings[0]);
    }

    public async function testInsertUsingWithEmptyColumns(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[], 1);
        await Models\Users::query($db)->insertUsing(
            vec[],
            Models\Users::query($db)->where(#id, 5),
        );
        self::assertSame(
            'INSERT INTO `users` SELECT `id`, `name`, `email`, `bio`, `score` FROM `users` WHERE `id` = ?',
            $db->statements[0],
        );
    }

    public async function testMySqlInsertOrIgnoreMethod(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::MYSQL, vec[], 1);
        $result = await Models\Users::query($db)->insertOrIgnore(vec[
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
        ]);
        self::assertSame(1, $result);
        self::assertSame(
            'INSERT IGNORE INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?)',
            $db->statements[0],
        );
    }

    public async function testSQLiteInsertOrIgnoreMethod(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[], 1);
        $result = await Models\Users::query($db)->insertOrIgnore(vec[
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
        ]);
        self::assertSame(1, $result);
        self::assertSame(
            'INSERT OR IGNORE INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?)',
            $db->statements[0],
        );
    }

    public function testInsertOrIgnoreMethod(): void {
        // The base grammar, as Laravel's, cannot ignore insert errors.
        $grammar = new BaseQueryGrammar();
        self::assertThrows(
            \RuntimeException::class,
            () ==> $grammar->compileInsertOrIgnore(
                'users',
                vec[dict['email' => 'foo']],
            ),
            'This database engine does not support inserting while ignoring errors.',
        );
    }

    public async function testMySqlInsertOrIgnoreReturningMethod(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::MYSQL);
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> Models\Users::query($db)->insertOrIgnoreReturning(vec[
                shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
            ]),
            'This database engine does not support insert or ignore with returning.',
        );
    }

    public async function testSqliteInsertOrIgnoreReturningMethod(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[dict['id' => 1]]);
        $rows = await Models\Users::query($db)->insertOrIgnoreReturning(
            vec[shape('id' => 1, 'name' => 'a', 'email' => 'foo')],
            vec[Models\UsersFields::id],
        );
        self::assertSame(vec[dict['id' => 1]], $rows);
        self::assertSame(
            'INSERT INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?) ON CONFLICT DO NOTHING RETURNING `id`',
            $db->statements[0],
        );

        $db = new RecordingExecutor(Dialect::SQLITE);
        await Models\Users::query($db)->insertOrIgnoreReturning(
            vec[shape('id' => 1, 'name' => 'a', 'email' => 'foo')],
            vec[Models\UsersFields::id, Models\UsersFields::email],
            vec[Models\UsersFields::email],
        );
        self::assertSame(
            'INSERT INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?) ON CONFLICT (`email`) DO NOTHING RETURNING `id`, `email`',
            $db->statements[0],
        );
    }

    public async function testInsertOrIgnoreReturningMethodWithEmptyValues(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE);
        self::assertSame(
            vec[],
            await Models\Users::query($db)->insertOrIgnoreReturning(vec[]),
        );
        self::assertSame(vec[], $db->statements);
    }

    public async function testInsertOrIgnoreReturningWithEmptyUniqueByArray(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> Models\Users::query(new RecordingExecutor(Dialect::SQLITE))
                ->insertOrIgnoreReturning(
                    vec[shape('id' => 1, 'name' => 'a', 'email' => 'foo')],
                    null,
                    vec[],
                ),
            'The unique columns must not be empty.',
        );
    }

    public async function testInsertOrIgnoreReturningWithEmptyReturning(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> Models\Users::query(new RecordingExecutor(Dialect::SQLITE))
                ->insertOrIgnoreReturning(
                    vec[shape('id' => 1, 'name' => 'a', 'email' => 'foo')],
                    vec[],
                ),
            'The returning columns must not be empty.',
        );
    }

    public async function testMySqlInsertOrIgnoreUsingMethod(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::MYSQL, vec[], 1);
        $result = await Models\Posts::query($db)->insertOrIgnoreUsing(
            vec[Models\PostsFields::title],
            Models\Users::query($db)->select(#name)->where(#id, 5),
        );
        self::assertSame(1, $result);
        self::assertSame(
            'INSERT IGNORE INTO `posts` (`title`) SELECT `name` FROM `users` WHERE `id` = ?',
            $db->statements[0],
        );
    }

    public async function testSQLiteInsertOrIgnoreUsingMethod(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[], 1);
        await Models\Posts::query($db)->insertOrIgnoreUsing(
            vec[],
            Models\Posts::query($db)->where(#id, 5),
        );
        self::assertSame(
            'INSERT OR IGNORE INTO `posts` SELECT `id`, `user_id`, `title`, `rating`, `metadata` FROM `posts` WHERE `id` = ?',
            $db->statements[0],
        );
    }

    public async function testInsertGetIdMethod(): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[dict['id' => 7]]);
        self::assertSame(
            7,
            await Models\Users::query($db)->insertGetId(
                shape('id' => 7, 'name' => 'a', 'email' => 'foo'),
            ),
        );
        self::assertSame(
            vec[
                'INSERT INTO `users` (`id`, `name`, `email`) VALUES (?, ?, ?)',
                'SELECT last_insert_rowid() AS id',
            ],
            $db->statements,
        );

        $db = new RecordingExecutor(Dialect::MYSQL, vec[dict['id' => 7]]);
        await Models\Users::query($db)->insertGetId(
            shape('id' => 7, 'name' => 'a', 'email' => 'foo'),
        );
        self::assertSame('SELECT LAST_INSERT_ID() AS id', $db->statements[1]);
    }

    public function testInsertGetIdWithEmptyValues(): void {
        self::assertSame(
            'INSERT INTO `users` () VALUES ()',
            (new MySqlGrammar())->compileInsertGetId('users', dict[], null)
                ->text(),
        );
        self::assertSame(
            'INSERT INTO `users` DEFAULT VALUES',
            (new SQLiteGrammar())->compileInsertGetId('users', dict[], null)
                ->text(),
        );
    }

    public async function testUpdateOrInsertMethod(): Awaitable<void> {
        // No match: one existence check, then an insert of both shapes.
        $db = new RecordingExecutor(Dialect::SQLITE);
        self::assertTrue(await Models\Users::query($db)->updateOrInsert(
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
            shape('bio' => 'bar'),
        ));
        self::assertSame(
            vec[
                'SELECT 1 FROM `users` WHERE `id` = ? AND `name` = ? AND `email` = ? LIMIT ?',
                'INSERT INTO `users` (`id`, `name`, `email`, `bio`) VALUES (?, ?, ?, ?)',
            ],
            $db->statements,
        );

        // A match: the first matching row is updated.
        $db = new RecordingExecutor(Dialect::SQLITE, vec[dict['1' => 1]], 1);
        self::assertTrue(await Models\Users::query($db)->updateOrInsert(
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
            shape('bio' => 'bar'),
        ));
        self::assertSame(
            'UPDATE `users` SET `bio` = ? WHERE `rowid` IN (SELECT `users`.`rowid` FROM `users` WHERE `id` = ? AND `name` = ? AND `email` = ? LIMIT ?)',
            $db->statements[1],
        );

        $db = new RecordingExecutor(Dialect::MYSQL, vec[dict['1' => 1]], 1);
        await Models\Users::query($db)->updateOrInsert(
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
            shape('bio' => 'bar'),
        );
        self::assertSame(
            'UPDATE `users` SET `bio` = ? WHERE `id` = ? AND `name` = ? AND `email` = ? LIMIT ?',
            $db->statements[1],
        );
    }

    public async function testUpdateOrInsertMethodWorksWithEmptyUpdateValues(
    ): Awaitable<void> {
        $db = new RecordingExecutor(Dialect::SQLITE, vec[dict['1' => 1]]);
        self::assertTrue(await Models\Users::query($db)->updateOrInsert(
            shape('id' => 1, 'name' => 'a', 'email' => 'foo'),
        ));
        self::assertCount(1, $db->statements);
    }

    // Added: Laravel compiles UPDATE ... FROM only for PostgreSQL.
    public async function testUpdateFromThrowsOnOtherEngines(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> self::users()->updateFrom(shape('bio' => 'x')),
            'This database engine does not support the updateFrom method.',
        );
    }

    public function testMergeWheresCanMergeWheresAndBindings(): void {
        $builder = self::users()->where(#name, 'foo');
        $builder->mergeWheres(
            vec[Sql::compare('email', Comparison::EQ, 'bar')],
        );
        self::assertSame(
            self::USERS.' WHERE `name` = ? AND `email` = ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['foo', 'bar'], $builder->getBindings());
    }

    // Added: lockForNoKeyUpdate() is FOR UPDATE, which needs a MySQL
    // transaction executor.
    public function testLockForNoKeyUpdate(): void {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> self::users(Dialect::MYSQL)->lockForNoKeyUpdate(),
        );
    }

    public function testBindingOrder(): void {
        $builder = self::users()->select(#id)
            ->join(self::posts(), $join ==> $join->where(#title, 'foo'))
            ->where(#score, 1)
            ->groupBy(#email)
            ->having(#score, 3, Comparison::GT)
            ->orderByRaw(Sql::raw('length(name) > ')->then(Sql::value('bar')));
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `posts`.`title` = ? WHERE `users`.`score` = ? GROUP BY `users`.`email` HAVING `users`.`score` > ? ORDER BY length(name) > ?',
            $builder->toSql()->text(),
        );
        self::assertSame(vec['foo', 1, 3, 'bar'], $builder->getBindings());
        self::assertSame(
            dict[
                'select' => vec[],
                'from' => vec[],
                'join' => vec['foo'],
                'where' => vec[1],
                'groupBy' => vec[],
                'having' => vec[3],
                'order' => vec['bar'],
                'union' => vec[],
                'unionOrder' => vec[],
            ],
            $builder->getRawBindings(),
        );
    }

    public function testCleanBindings(): void {
        self::assertSame(
            vec[1, 'a', null],
            self::users()->cleanBindings(
                vec[1, new Expression(Sql::raw('NOW()')), 'a', null],
            ),
        );
    }

    // Added: groupLimit() numbers each group's rows and keeps the first n,
    // as Laravel compiles eager-load limits.
    public function testGroupLimit(): void {
        $builder = self::posts()->select(#id)
            ->orderBy(#id, Direction::DESC)
            ->groupLimit(2, #user_id);
        self::assertSame(
            'SELECT * FROM (SELECT `id`, ROW_NUMBER() OVER (PARTITION BY `user_id` ORDER BY `id` DESC) AS `laravel_row` FROM `posts` WHERE 1 = 1) AS `laravel_table` WHERE `laravel_row` <= 2 ORDER BY `laravel_row`',
            $builder->toSql()->text(),
        );

        $builder = self::posts()->select(#id)->skip(1)->groupLimit(2, #user_id);
        self::assertSame(
            'SELECT * FROM (SELECT `id`, ROW_NUMBER() OVER (PARTITION BY `user_id`) AS `laravel_row` FROM `posts` WHERE 1 = 1) AS `laravel_table` WHERE `laravel_row` <= 3 AND `laravel_row` > 1 ORDER BY `laravel_row`',
            $builder->toSql()->text(),
        );
    }

    public function testGetProcessor(): void {
        self::assertInstanceOf(
            \Illuminate\Database\Query\Processors\MySqlProcessor::class,
            self::users(Dialect::MYSQL)->getProcessor(),
        );
        self::assertInstanceOf(
            \Illuminate\Database\Query\Processors\SQLiteProcessor::class,
            self::users()->getProcessor(),
        );
    }

    private static function users(
        Dialect $dialect = Dialect::SQLITE,
    ): Models\UsersQuery {
        return Models\Users::query(new RecordingExecutor($dialect));
    }

    private static function posts(
        Dialect $dialect = Dialect::SQLITE,
    ): Models\PostsQuery {
        return Models\Posts::query(new RecordingExecutor($dialect));
    }

    // Each post's title, correlated with the outer users row.
    private static function correlatedPosts(
        Dialect $dialect = Dialect::SQLITE,
    ): Models\PostsQuery {
        return self::posts($dialect)->select(#title)
            ->whereRaw(
                Sql::column('posts', 'user_id')->then(Sql::raw(' = '))
                    ->then(Sql::column('users', 'id')),
            );
    }
}

// Records each statement and answers every one with the same rows.
final class RecordingExecutor implements \Hacklar\Executor {
    public vec<string> $statements = vec[];
    public vec<vec<\HackCompat\Scalar>> $bindings = vec[];

    public function __construct(
        private Dialect $dialect,
        private vec<\HackCompat\RawRow> $rows = vec[],
        private int $affected = 0,
    ) {}

    public function dialect(): Dialect {
        return $this->dialect;
    }

    public async function execute(
        Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->statements[] = $sql->text();
        $this->bindings[] = $sql->bindings();
        return shape('rows' => $this->rows, 'affected' => $this->affected);
    }
}

// The engine-neutral grammar, for the cases Laravel runs on its base one.
final class BaseQueryGrammar
    extends \Illuminate\Database\Query\Grammars\Grammar {
    <<__Override>>
    public function dialect(): Dialect {
        return Dialect::SQLITE;
    }

    <<__Override>>
    protected function compileNoLimit(): Sql {
        return Sql::raw(' LIMIT -1');
    }

    <<__Override>>
    protected function compileDatePart(
        \HackCompat\Database\DatePart $_part,
        Sql $column,
    ): Sql {
        return $column;
    }
}

<<__EntryPoint>>
async function database_query_builder_test(): Awaitable<void> {
    await (new DatabaseQueryBuilderTest())->run();
}

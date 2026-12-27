//! Plan the six-source recovery frame with the shared header checks.

module wheeler.compiler.graphs.six.plans;

import wheeler.compiler.graphs.matrix;
import wheeler.compiler.graphs.seven.plans;

classical class SixGraphPlans {
  /// The seventh loan is outside the active prefix. Reuse the last
  /// immutable source just as the executor does for this frame.
  public BoundedGraphPlan planSixConstantGraph(
    borrow utf8 first,
    borrow utf8 second,
    borrow utf8 third,
    borrow utf8 fourth,
    borrow utf8 fifth,
    borrow utf8 sixth,
    borrow utf8 root
  ) {
    return planHeaderGraph(6, first, second, third, fourth, fifth, sixth, sixth, root);
  }
}

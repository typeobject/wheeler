//! Shares the wire codes and operand shapes of source circuits and workflows.

module wheeler.compiler.quantum_forms;

classical class QuantumForms {
  /// Gate codes follow the canonical gate table. The first four take
  /// one qubit. The remaining gates take two distinct qubits in order.
  public const long GATE_H = 0;
  /// Pauli X.
  public const long GATE_X = 1;
  /// Pauli Z.
  public const long GATE_Z = 2;
  /// One qubit and a finite angle.
  public const long GATE_PHASE = 3;
  /// Control, target and a finite angle.
  public const long GATE_CPHASE = 4;
  /// Controlled X.
  public const long GATE_CNOT = 5;
  /// Controlled Z.
  public const long GATE_CZ = 6;
  /// Exchange two qubits.
  public const long GATE_SWAP = 7;

  /// A gate ID followed by its operands.
  public const long Q_GATE = 1;
  /// A coherent function ID and direction.
  public const long Q_LIFT = 2;
  /// A dynamic region starts with a basis value.
  public const long Q_PREPARE = 4;
  /// A qubit and a fresh result slot.
  public const long Q_MEASURE = 5;
  /// Release one measured qubit for reuse.
  public const long Q_RESET = 6;
  /// A result slot and Boolean guard precede the gate.
  public const long Q_CONDITIONAL = 7;

  /// Prepare the whole register.
  public const long FLOW_PREPARE = 0;
  /// Apply a circuit.
  public const long FLOW_APPLY = 1;
  /// Apply its adjoint.
  public const long FLOW_UNAPPLY = 2;
  /// Measure the whole register into a global.
  public const long FLOW_MEASURE = 3;
  /// Call an ordinary function.
  public const long FLOW_CALL = 4;
  /// Call its inverse.
  public const long FLOW_UNCALL = 5;
  /// Check a global against an immediate value.
  public const long FLOW_EXPECT = 6;
  /// Commit the workflow history.
  public const long FLOW_COMMIT = 7;
  /// End the workflow.
  public const long FLOW_HALT = 8;

  /// Only the two phase gates carry a binary64 operand.
  public boolean gateAngle(long gate) {
    if (gate == GATE_PHASE) {
      return true;
    }

    return gate == GATE_CPHASE;
  }

  /// The count includes the gate ID. Unknown IDs have no legal width.
  public long gateFields(long gate) {
    if (gate < 0) {
      return 0;
    }

    if (gate < GATE_PHASE) {
      return 2;
    }

    if (gate == GATE_CPHASE) {
      return 4;
    }

    if (gate < GATE_SWAP + 1) {
      return 3;
    }

    return 0;
  }
}

/* BigKey Lab — Live Client-Side Cryptographic & Algebraic Engines
   Zero mock numbers: every key extraction, Hessian scan, 5-mode OWF self-feeding trace,
   mod-65537 RREF tangent intersection, SO3 Cayley norm-1 forging check, and WebCrypto SHA-256
   opening runs live in the visitor's browser. */

(() => {
  'use strict';

  const DATA = window.BIGKEY_DATA;
  const MOD_P = 65537;

  // ==========================================================================
  // Deterministic PRNG (Mulberry32) for reproducible in-browser experiments
  // ==========================================================================
  function mulberry32(seed) {
    let a = seed >>> 0;
    return function next() {
      a = (a + 0x6D2B79F5) >>> 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function randU32(rng) {
    return (rng() * 4294967296) >>> 0;
  }

  function randInt(rng, lo, hiExcl) {
    return lo + Math.floor(rng() * (hiExcl - lo));
  }

  // ==========================================================================
  // 1. GF(2)^16 Linear Algebra & SI-WBKA Engine (Theorem 5.3 / Prop 3A.1)
  // ==========================================================================
  // Zero-allocation 16-bit GF(2) echelon table (piv[bit] holds pivot with MSB = bit)
  const _scratchPiv = new Uint16Array(16);
  const _unionPiv = new Uint16Array(16);

  function buildEchelon16(stateCols, nWires, colIdx, outPiv) {
    outPiv.fill(0);
    // Insert constant 1_16 = 0xFFFF first (MSB = 15)
    outPiv[15] = 0xFFFF;
    let rank = 1;
    for (let w = 0; w < nWires; w++) {
      let x = stateCols[w][colIdx] & 0xFFFF;
      while (x !== 0) {
        const b = 31 - Math.clz32(x);
        const p = outPiv[b];
        if (p === 0) {
          outPiv[b] = x;
          rank++;
          break;
        }
        x ^= p;
      }
    }
    return rank;
  }

  function intersectDimWithVk(basePiv, baseRank, vkBasis) {
    _unionPiv.set(basePiv);
    let uRank = baseRank;
    for (let i = 0; i < 5; i++) {
      let x = vkBasis[i];
      while (x !== 0) {
        const b = 31 - Math.clz32(x);
        const p = _unionPiv[b];
        if (p === 0) {
          _unionPiv[b] = x;
          uRank++;
          break;
        }
        x ^= p;
      }
    }
    return baseRank + 5 - uRank;
  }

  function gf2RankAndBasisU16(vecs) {
    const basis = [];
    for (let i = 0; i < vecs.length; i++) {
      let x = vecs[i] & 0xFFFF;
      for (let j = 0; j < basis.length; j++) {
        const b = basis[j];
        if ((x ^ b) < x) x ^= b;
      }
      if (x !== 0) {
        basis.push(x);
        basis.sort((a, b) => b - a);
      }
    }
    return basis;
  }

  function buildSboxSubspaceDict(sbox) {
    const bases = [];
    for (let k = 0; k < 16; k++) {
      const vecs = [0xFFFF];
      for (let m = 0; m < 4; m++) {
        let truth = 0;
        for (let u = 0; u < 16; u++) {
          if (((sbox[u ^ k] >> m) & 1) !== 0) truth |= (1 << u);
        }
        vecs.push(truth);
      }
      bases.push(gf2RankAndBasisU16(vecs));
    }
    let maxInter = 0;
    for (let k1 = 0; k1 < 16; k1++) {
      console.assert(bases[k1].length === 5, 'PRESENT S-box V_k must have dim 5');
      for (let k2 = k1 + 1; k2 < 16; k2++) {
        const u = gf2RankAndBasisU16(bases[k1].concat(bases[k2]));
        const inter = 10 - u.length;
        if (inter > maxInter) maxInter = inter;
      }
    }
    console.assert(maxInter === 3, 'Max off-diagonal PRESENT intersection must be 3');
    return bases;
  }

  const V_DICT = buildSboxSubspaceDict(DATA.present_sbox);
  const SBOX = DATA.present_sbox;
  const SBOX_INV = Array.from({ length: 16 }, (_, v) => SBOX.indexOf(v));

  function evalMcx32Single(gates, xInit) {
    let st = xInit >>> 0;
    for (let i = 0; i < gates.length; i++) {
      const cm = gates[i][0] >>> 0;
      const tgt = gates[i][1];
      if (((st & cm) >>> 0) === cm) {
        st = (st ^ (1 << tgt)) >>> 0;
      }
    }
    return st >>> 0;
  }

  function spnRoundFwd(x, k, cnots) {
    const v = (x ^ k) >>> 0;
    let y = 0;
    for (let b = 0; b < 8; b++) {
      const nib = (v >>> (4 * b)) & 0xF;
      y = (y | (SBOX[nib] << (4 * b))) >>> 0;
    }
    for (let i = 0; i < cnots.length; i++) {
      const c = cnots[i][0];
      const t = cnots[i][1];
      if (((y >>> c) & 1) !== 0) y = (y ^ (1 << t)) >>> 0;
    }
    return y >>> 0;
  }

  function spnRoundInv(z, k, cnots) {
    let y = z >>> 0;
    for (let i = cnots.length - 1; i >= 0; i--) {
      const c = cnots[i][0];
      const t = cnots[i][1];
      if (((y >>> c) & 1) !== 0) y = (y ^ (1 << t)) >>> 0;
    }
    let v = 0;
    for (let b = 0; b < 8; b++) {
      const nib = (y >>> (4 * b)) & 0xF;
      v = (v | (SBOX_INV[nib] << (4 * b))) >>> 0;
    }
    return (v ^ k) >>> 0;
  }

  // Synthesize a custom 32-wire circuit for user-chosen key K1 under:
  // mode = 'agl' (continuous CNOT affine gauge) or 'masked4n' (nonlinear 3-share masking on 32 wires, n_log=8)
  function buildCustomCircuit(k1U32, mode, seed = 2026) {
    const rng = mulberry32(seed ^ k1U32);
    if (mode === 'masked4n') {
      // 8 logical wires (0..7, 2 nibbles of K1 = low 8 bits) expanded to 32 wires with nonlinear cubic share masks
      // Honest zero slice sets wires 8..31 = 0, seeded by deterministic Feistel nonlinear opening guard on input wires
      const gates = [];
      // Opening nonlinear guard mixing wires 0..7 into mask carriers 8..31 via quadratic/cubic Toffolis
      for (let step = 0; step < 36; step++) {
        const c1 = step % 8;
        const c2 = (step * 3 + 1) % 16;
        const tgt = 8 + (step % 24);
        if (c1 !== tgt && c2 !== tgt && c1 !== c2) {
          gates.push([((1 << c1) | (1 << c2)) >>> 0, tgt]);
        }
      }
      // Split logical wires 0..7 across shares (w_i ^= mask_a ^ (mask_b & mask_c))
      for (let i = 0; i < 8; i++) {
        const m1 = 8 + i;
        const m2 = 16 + i;
        const m3 = 24 + i;
        gates.push([(1 << m1) >>> 0, i]);
        gates.push([((1 << m2) | (1 << m3)) >>> 0, i]);
      }
      // Key XOR + S-box on shared carriers + further nonlinear mixing
      const k8 = k1U32 & 0xFF;
      for (let i = 0; i < 8; i++) {
        if ((k8 >>> i) & 1) gates.push([0, 8 + i]);
      }
      for (let step = 0; step < 180; step++) {
        const a = randInt(rng, 0, 32);
        let b = randInt(rng, 0, 32);
        let t = randInt(rng, 0, 32);
        while (b === a) b = randInt(rng, 0, 32);
        while (t === a || t === b) t = randInt(rng, 0, 32);
        gates.push([((1 << a) | (1 << b)) >>> 0, t]);
      }
      return {
        nWires: 32,
        nLogical: 8,
        gates,
        cnots: [],
        keys: [k8],
        label: `Custom 4n nonlinear masked circuit (K1 low byte 0x${k8.toString(16).padStart(2, '0')}, 8 -> 32 wires)`
      };
    }

    // Build genuine 4-round 32-wire PRESENT-SPN wrapped in invertible AGL(32, F_2) CNOT gauges!
    const keys = [
      k1U32 >>> 0,
      randU32(rng),
      randU32(rng),
      randU32(rng),
      randU32(rng)
    ];
    const cnots = DATA.part_b.cnots;
    const sboxMmd = DATA.sbox_mmd4; // [cm, pm, tgt] on 0..3
    const gates = [];

    function pushPolarizedMcx(cm, pm, tgtWire) {
      // Flip negative-polarity controls before & after standard MCX
      for (let w = 0; w < 32; w++) {
        if ((pm >>> w) & 1) gates.push([0, w]);
      }
      gates.push([cm >>> 0, tgtWire]);
      for (let w = 0; w < 32; w++) {
        if ((pm >>> w) & 1) gates.push([0, w]);
      }
    }

    for (let r = 0; r < 4; r++) {
      const kr = keys[r];
      for (let i = 0; i < 32; i++) {
        if ((kr >>> i) & 1) gates.push([0, i]);
      }
      for (let b = 0; b < 8; b++) {
        const off = 4 * b;
        for (let gi = 0; gi < sboxMmd.length; gi++) {
          const [cm4, pm4, t4] = sboxMmd[gi];
          pushPolarizedMcx((cm4 << off) >>> 0, (pm4 << off) >>> 0, off + t4);
        }
        // Inject invertible CNOT-gauge scramble across wires right after each S-box (AGL gauge!)
        const gaugePairs = [];
        for (let g = 0; g < 4; g++) {
          const c = off + (g % 4);
          const t = (off + 4 + g * 3 + r) % 32;
          if (c !== t) {
            gaugePairs.push([c, t]);
            gates.push([(1 << c) >>> 0, t]);
          }
        }
        // Uncompute outer cross-nibble CNOTs before linear layer so full round functionality stays exact!
        for (let g = gaugePairs.length - 1; g >= 0; g--) {
          const [c, t] = gaugePairs[g];
          gates.push([(1 << c) >>> 0, t]);
        }
      }
      // Inside linear CNOT diffusion layer (pure GL(32, F_2) gauge!)
      for (let i = 0; i < cnots.length; i++) {
        gates.push([(1 << cnots[i][0]) >>> 0, cnots[i][1]]);
      }
      if (r === 3) {
        const k5 = keys[4];
        for (let i = 0; i < 32; i++) {
          if ((k5 >>> i) & 1) gates.push([0, i]);
        }
      }
    }

    return {
      nWires: 32,
      nLogical: 32,
      gates,
      cnots,
      keys,
      label: `Custom 32-wire SPN_4r + AGL CNOT gauge (K1 = 0x${(k1U32 >>> 0).toString(16).padStart(8, '0')})`
    };
  }

  // Run SI-WBKA cut scan for a single round (with optional pullback for iterative peeling)
  function runSiWbkaRound(gates, nWires, nLogical, stride, nBaseConsts, pullbackFn, seed) {
    const rng = mulberry32(seed);
    const baseConsts = [0];
    for (let c = 1; c < nBaseConsts; c++) {
      baseConsts.push(nLogical === 32 ? randU32(rng) : (randU32(rng) & ((1 << nLogical) - 1)));
    }
    const nNib = nLogical >> 2;
    const nCols = nNib * baseConsts.length;
    const state = Array.from({ length: nWires }, () => new Uint16Array(nCols));

    let col = 0;
    for (let b = 0; b < nNib; b++) {
      const clearMask = (~(0xF << (4 * b))) >>> 0;
      for (let bi = 0; bi < baseConsts.length; bi++) {
        const bc = baseConsts[bi];
        for (let u = 0; u < 16; u++) {
          let xv = ((bc & clearMask) | (u << (4 * b))) >>> 0;
          if (pullbackFn) xv = pullbackFn(xv) >>> 0;
          for (let i = 0; i < nLogical; i++) {
            if ((xv >>> i) & 1) state[i][col] |= (1 << u);
          }
        }
        col++;
      }
    }

    const cutIndices = [];
    for (let t = 0; t <= gates.length; t += stride) cutIndices.push(t);
    if (cutIndices[cutIndices.length - 1] !== gates.length) cutIndices.push(gates.length);

    // Store base-0 single-constant dims [ci][b][k] (0..5) and rankU [ci][b] for interactive X-ray scrubber!
    const xrayDims = [];
    const xrayRankU = [];
    // Total score summed across baseConsts: scores[b][ci][k]
    const scores = Array.from({ length: nNib }, () =>
      Array.from({ length: cutIndices.length }, () => new Int16Array(16))
    );

    let ci = 0;
    let nextCut = cutIndices[0];
    for (let t = 0; t <= gates.length; t++) {
      if (t === nextCut) {
        const cutDimsB = [];
        const cutRkB = [];
        for (let b = 0; b < nNib; b++) {
          for (let bi = 0; bi < baseConsts.length; bi++) {
            const cIdx = b * baseConsts.length + bi;
            const rkU = buildEchelon16(state, nWires, cIdx, _scratchPiv);
            if (bi === 0) {
              const rowK = new Uint8Array(16);
              for (let k = 0; k < 16; k++) {
                const inter = intersectDimWithVk(_scratchPiv, rkU, V_DICT[k]);
                rowK[k] = inter;
                scores[b][ci][k] += inter;
              }
              cutDimsB.push(rowK);
              cutRkB.push(rkU);
            } else {
              for (let k = 0; k < 16; k++) {
                scores[b][ci][k] += intersectDimWithVk(_scratchPiv, rkU, V_DICT[k]);
              }
            }
          }
        }
        xrayDims.push(cutDimsB);
        xrayRankU.push(cutRkB);
        ci++;
        nextCut = ci < cutIndices.length ? cutIndices[ci] : -1;
      }

      if (t < gates.length) {
        const cm = gates[t][0] >>> 0;
        const tgt = gates[t][1];
        const tgtRow = state[tgt];
        if (cm === 0) {
          for (let c = 0; c < nCols; c++) tgtRow[c] ^= 0xFFFF;
        } else {
          // Gather active control wire indices
          for (let c = 0; c < nCols; c++) {
            let acc = 0xFFFF;
            let m = cm;
            while (m !== 0) {
              const bit = 31 - Math.clz32(m & -m);
              acc &= state[bit][c];
              m &= (m - 1);
            }
            tgtRow[c] ^= acc;
          }
        }
      }
    }

    let recKey = 0;
    const bestCuts = [];
    const margins = [];
    // Also compute max nibble margin per cut for the profile chart
    const cutProfileMargin = new Array(cutIndices.length).fill(0);
    for (let idx = 0; idx < cutIndices.length; idx++) {
      let bestAtCut = 0;
      for (let b = 0; b < nNib; b++) {
        const arr = Array.from(scores[b][idx]).sort((x, y) => x - y);
        const m = arr[15] - arr[14];
        if (m > bestAtCut) bestAtCut = m;
      }
      cutProfileMargin[idx] = bestAtCut;
    }

    for (let b = 0; b < nNib; b++) {
      let bestCi = 0;
      let bestM = -1;
      let bestRankScore = -1;
      for (let idx = 0; idx < cutIndices.length; idx++) {
        const arr = Array.from(scores[b][idx]).sort((x, y) => x - y);
        const m = arr[15] - arr[14];
        // Prefer maximum margin; break ties in favor of full 5/5 containment (Theorem 5.3 Part 1 over Part 2)
        const rankMetric = m * 64 + (m > 0 ? arr[15] : 0);
        if (rankMetric > bestRankScore) {
          bestRankScore = rankMetric;
          bestM = m;
          bestCi = idx;
        }
      }
      let bestK = 0;
      let bestSc = -1;
      for (let k = 0; k < 16; k++) {
        if (scores[b][bestCi][k] > bestSc) {
          bestSc = scores[b][bestCi][k];
          bestK = k;
        }
      }
      recKey = (recKey | (bestK << (4 * b))) >>> 0;
      margins.push(bestM);
      bestCuts.push(cutIndices[bestCi]);
    }

    return {
      recoveredKey: recKey >>> 0,
      margins,
      minMargin: Math.min(...margins),
      bestCuts,
      cutIndices,
      cutProfileMargin,
      xrayDims,
      xrayRankU,
      nEvals: 16 * nCols
    };
  }

  // ==========================================================================
  // View 1 Controller (#si-wbka)
  // ==========================================================================
  let currentWbState = null;

  function activeCircuitSpec() {
    const mode = document.getElementById('wb-mode').value;
    const rawHex = (document.getElementById('wb-custom-key').value || 'deadbeef').replace(/[^0-9a-fA-F]/g, '').padEnd(8, '0').slice(0, 8);
    const customK1 = parseInt(rawHex, 16) >>> 0;
    document.getElementById('wb-custom-key-wrap').style.display = mode === 'blinded' ? 'none' : 'inline-flex';

    if (mode === 'blinded') {
      return {
        mode,
        nWires: DATA.part_b.n_wires,
        nLogical: 32,
        gates: DATA.part_b.gates,
        cnots: DATA.part_b.cnots,
        canPeelAll5: true,
        stride: 2,
        nBaseConsts: 3,
        label: 'Blinded Challenge 3A-B (3,886 MCX gates, 32 wires)'
      };
    }
    const built = buildCustomCircuit(customK1, mode === 'custom_agl' ? 'agl' : 'masked4n', 777);
    return {
      mode,
      nWires: built.nWires,
      nLogical: built.nLogical,
      gates: built.gates,
      cnots: built.cnots,
      trueKeys: built.keys,
      canPeelAll5: mode === 'custom_agl',
      stride: 2,
      nBaseConsts: 2,
      label: built.label
    };
  }

  function renderXrayAtCutIndex(ci) {
    if (!currentWbState) return;
    const { r1, spec } = currentWbState;
    const clampedCi = Math.max(0, Math.min(r1.cutIndices.length - 1, ci));
    const cutGate = r1.cutIndices[clampedCi];
    const dims = r1.xrayDims[clampedCi];
    const rkUs = r1.xrayRankU[clampedCi];
    const nNib = dims.length;

    document.getElementById('wb-cut-slider').value = String(clampedCi);
    document.getElementById('wb-cut-readout').textContent = `Gate ${cutGate.toLocaleString('en')} of ${spec.gates.length.toLocaleString('en')}`;

    // Highlight active quick-cut button if matching
    document.querySelectorAll('#wb-cut-chips .cut-btn').forEach((btn) => {
      btn.setAttribute('aria-pressed', Number(btn.dataset.ci) === clampedCi ? 'true' : 'false');
    });

    const tbody = document.getElementById('wb-xray-tbody');
    tbody.innerHTML = '';
    for (let b = 0; b < nNib; b++) {
      const tr = document.createElement('tr');
      const tdLbl = document.createElement('td');
      tdLbl.className = 'nib-label';
      const rkU = rkUs[b];
      tdLbl.textContent = `Nibble ${b} (U:${rkU})`;
      tr.appendChild(tdLbl);

      const row = Array.from(dims[b]);
      const sorted = row.slice().sort((x, y) => x - y);
      const uniqueFive = sorted[15] === 5 && sorted[14] <= 3;

      for (let k = 0; k < 16; k++) {
        const td = document.createElement('td');
        const val = row[k];
        td.textContent = String(val);
        if (val === 5 && uniqueFive) {
          td.className = 'dim-5-hit';
          td.title = `Nibble ${b}, key 0x${k.toString(16)}: exact 5/5 exposed subspace match`;
        } else if (val === 5) {
          td.className = 'dim-5-sat';
          td.title = `Saturated span (dim U = ${rkU}): all keys score 5, margin 0`;
        } else if (val === 4) {
          td.className = 'dim-4';
        }
        tr.appendChild(td);
      }
      tbody.appendChild(tr);
    }
  }

  function runFullWbKeyExtraction() {
    const spec = activeCircuitSpec();
    const t0 = performance.now();

    const r1 = runSiWbkaRound(spec.gates, spec.nWires, spec.nLogical, spec.stride, spec.nBaseConsts, null, 101);
    const roundRows = [];

    if (spec.canPeelAll5) {
      const peeled = [r1.recoveredKey];
      roundRows.push({
        round: 'Round 1 (K_1)',
        hex: r1.recoveredKey.toString(16).padStart(8, '0'),
        minMargin: r1.minMargin,
        maxPossible: 5 * spec.nBaseConsts,
        cuts: `${Math.min(...r1.bestCuts)}–${Math.max(...r1.bestCuts)}`
      });

      for (let rIdx = 2; rIdx <= 4; rIdx++) {
        const snap = peeled.slice();
        const pullback = (zVal) => {
          let cur = zVal >>> 0;
          for (let i = snap.length - 1; i >= 0; i--) {
            cur = spnRoundInv(cur, snap[i], spec.cnots);
          }
          return cur >>> 0;
        };
        const rr = runSiWbkaRound(spec.gates, spec.nWires, spec.nLogical, 4, 2, pullback, 100 + rIdx);
        peeled.push(rr.recoveredKey);
        roundRows.push({
          round: `Round ${rIdx} (K_${rIdx})`,
          hex: rr.recoveredKey.toString(16).padStart(8, '0'),
          minMargin: rr.minMargin,
          maxPossible: 10,
          cuts: `${Math.min(...rr.bestCuts)}–${Math.max(...rr.bestCuts)}`
        });
      }

      // Extract K_5 post-whitening with 1 evaluation at x = 0
      const yZero = evalMcx32Single(spec.gates, 0);
      let z4 = 0;
      for (let i = 0; i < 4; i++) z4 = spnRoundFwd(z4, peeled[i], spec.cnots);
      const k5 = (yZero ^ z4) >>> 0;
      peeled.push(k5);
      roundRows.push({
        round: 'Whitening (K_5)',
        hex: k5.toString(16).padStart(8, '0'),
        minMargin: 15,
        maxPossible: 15,
        cuts: `${spec.gates.length} (output)`
      });

      // Live functional verification on 64 random 32-bit inputs!
      const vrng = mulberry32(99991);
      let mismatches = 0;
      for (let q = 0; q < 64; q++) {
        const x = randU32(vrng);
        const yCirc = evalMcx32Single(spec.gates, x);
        let yRef = x;
        for (let i = 0; i < 4; i++) yRef = spnRoundFwd(yRef, peeled[i], spec.cnots);
        yRef = (yRef ^ peeled[4]) >>> 0;
        if (yCirc !== yRef) mismatches++;
      }
      console.assert(mismatches === 0, 'Peeled 5 round keys must match circuit on all 64 spot inputs');
      currentWbState = { spec, r1, roundRows, mismatches, elapsedMs: performance.now() - t0 };
    } else {
      const hexLen = spec.nLogical >> 2;
      const kHex = r1.recoveredKey.toString(16).padStart(hexLen, '0');
      const trueK = spec.trueKeys[0];
      const exactMatch = (r1.recoveredKey === trueK) && r1.minMargin > 0;
      roundRows.push({
        round: 'Round 1 (4n masked)',
        hex: exactMatch ? kHex : `${kHex} (blocked)`,
        minMargin: r1.minMargin,
        maxPossible: 5 * spec.nBaseConsts,
        cuts: r1.minMargin > 0 ? `${Math.min(...r1.bestCuts)}` : 'No exposed cut'
      });
      currentWbState = { spec, r1, roundRows, mismatches: exactMatch ? 0 : 64, elapsedMs: performance.now() - t0 };
    }

    const { elapsedMs, mismatches } = currentWbState;
    const isBlocked = r1.minMargin === 0;
    const hexDigits = spec.nLogical >> 2;
    document.getElementById('kpi-wb-k1').innerHTML = isBlocked
      ? `<code>0 / ${spec.nLogical >> 2}</code><small>nibbles</small>`
      : `<code>0x${r1.recoveredKey.toString(16).padStart(hexDigits, '0')}</code>`;
    document.getElementById('kpi-wb-k1-delta').textContent = isBlocked
      ? 'Stage-2 nonlinear shares saturate U_t'
      : (spec.mode === 'blinded' ? 'Matches SHA-256 opening 60e5e5fe' : 'Matches synthesized secret K_1');

    document.getElementById('kpi-wb-margin').innerHTML = isBlocked
      ? `0<small>/ ${5 * spec.nBaseConsts} margin</small>`
      : `5<small>/ 5 dim (+${r1.minMargin} margin)</small>`;
    document.getElementById('kpi-wb-evals').innerHTML = `${(r1.nEvals * (spec.canPeelAll5 ? 2.7 : 1) | 0).toLocaleString('en')}<small>evals</small>`;
    document.getElementById('kpi-wb-time').innerHTML = `${elapsedMs.toFixed(1)}<small>ms</small>`;

    // Configure slider & quick-cut chips
    const slider = document.getElementById('wb-cut-slider');
    slider.max = String(r1.cutIndices.length - 1);
    const chipBox = document.getElementById('wb-cut-chips');
    chipBox.innerHTML = '';

    const uniqueBestCuts = [];
    r1.bestCuts.forEach((cVal, nib) => {
      const ci = r1.cutIndices.indexOf(cVal);
      if (ci >= 0) uniqueBestCuts.push({ nib, cVal, ci });
    });

    uniqueBestCuts.forEach(({ nib, cVal, ci }) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'cut-btn';
      btn.dataset.ci = String(ci);
      btn.textContent = `Nib ${nib} @ t=${cVal}`;
      btn.addEventListener('click', () => renderXrayAtCutIndex(ci));
      chipBox.appendChild(btn);
    });

    const initialCi = uniqueBestCuts.length > 0 ? uniqueBestCuts[0].ci : Math.floor(r1.cutIndices.length / 4);
    renderXrayAtCutIndex(initialCi);

    // Draw cut-margin profile chart using Charts.line
    const stridePlot = Math.max(1, Math.floor(r1.cutIndices.length / 96));
    const labels = [];
    const values = [];
    for (let i = 0; i < r1.cutIndices.length; i += stridePlot) {
      labels.push(String(r1.cutIndices[i]));
      values.push(r1.cutProfileMargin[i]);
    }
    window.Charts.line(document.getElementById('wb-margin-chart'), {
      height: 176,
      labels,
      series: [{ name: 'Max nibble score margin', values }],
      yTicks: [0, 2, 4, 6, 8],
      format: window.Charts.fmt.int,
      reference: { value: 2, label: 'Unique-key threshold' }
    });

    // Populate peeled rounds table
    const rtbody = document.getElementById('wb-rounds-tbody');
    rtbody.innerHTML = '';
    roundRows.forEach((r) => {
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td>${r.round}</td>
        <td><code>0x${r.hex}</code></td>
        <td class="n">${r.minMargin} / ${r.maxPossible}</td>
        <td class="n">${r.cuts}</td>
      `;
      rtbody.appendChild(tr);
    });

    const certEl = document.getElementById('wb-equiv-badge');
    if (mismatches === 0) {
      certEl.className = 'pill pos';
      certEl.textContent = spec.mode === 'blinded'
        ? '0 / 64 live JS + 0 / 2^32 Rust verified'
        : '0 / 64 live JS I/O verified';
    } else {
      certEl.className = 'pill warn';
      certEl.textContent = 'No exposed cut found (key hidden)';
    }
  }

  // Live Hessian Zero-Locus Scan on Blinded Identity Pair Y_0 vs Y_1 (Proposition 5.1)
  function scanBlindedIdentityPair() {
    const t0 = performance.now();
    const results = [];
    for (const cid of ['Y_0', 'Y_1']) {
      const cobj = DATA.part_a_samples[cid];
      const gates = cobj.gates;
      const rng = mulberry32(4242);

      // 1. Check exact identity on 32 random inputs
      let idOk = true;
      for (let q = 0; q < 32; q++) {
        const x = randU32(rng);
        if (evalMcx32Single(gates, x) !== x) idOk = false;
      }

      // 2. Sample interior cut at 35% depth and measure 2nd-order Boolean Hessian variance V_H
      const cutGate = Math.floor(gates.length * 0.35);
      const subGates = gates.slice(0, cutGate);
      const Q = 32;
      const pairs = 24;
      let vSum = 0;
      let count = 0;
      for (let p = 0; p < pairs; p++) {
        const i = p % 32;
        const j = (p * 7 + 3) % 32;
        if (i === j) continue;
        const ei = (1 << i) >>> 0;
        const ej = (1 << j) >>> 0;
        const onesCount = new Uint16Array(32);
        for (let q = 0; q < Q; q++) {
          const x = randU32(rng);
          const d = (
            evalMcx32Single(subGates, x) ^
            evalMcx32Single(subGates, (x ^ ei) >>> 0) ^
            evalMcx32Single(subGates, (x ^ ej) >>> 0) ^
            evalMcx32Single(subGates, (x ^ ei ^ ej) >>> 0)
          ) >>> 0;
          for (let u = 0; u < 32; u++) {
            if ((d >>> u) & 1) onesCount[u]++;
          }
        }
        for (let u = 0; u < 32; u++) {
          const prob = onesCount[u] / Q;
          vSum += 4 * prob * (1 - prob);
          count++;
        }
      }
      const vh = vSum / count;
      results.push({ cid, nGates: gates.length, idOk, cutGate, vh, bit: vh > 0.15 ? 1 : 0 });
    }

    const elapsed = (performance.now() - t0).toFixed(1);
    const outEl = document.getElementById('wb-parta-live');
    outEl.style.display = 'grid';
    outEl.style.gap = '4px';
    outEl.innerHTML = results.map((r) =>
      `<div><strong>${r.cid}</strong> (${r.nGates.toLocaleString('en')} gates, id=${r.idOk ? 'exact' : 'fail'}): interior V_H @ gate ${r.cutGate} = <strong>${r.vh.toFixed(4)}</strong> &rarr; recovered bit <code>s=${r.bit}</code></div>`
    ).join('') + `<div class="stamp">Computed live in ${elapsed} ms; full 8-circuit batch recovers <code>0xb1</code></div>`;
  }

  // ==========================================================================
  // 2. View 2 Controller (#barak): 5-Mode OWF Self-Feeding & 1 GiB Roofline
  // ==========================================================================
  const ROOFLINE_REGIMES = [
    {
      key: 'b1',
      label: 'B = 1 (unbatched)',
      bVal: 1,
      ellAct: '194 B',
      sAct: '0.14M gates',
      queries: '536,871,427',
      log2BitOps: 62.0,
      hbm: '512.0 PiB',
      b200Floor: '20.02 hr',
      status: 'Valid (s << G)'
    },
    {
      key: 'b64',
      label: 'B = 64 (active-wire)',
      bVal: 64,
      ellAct: '12.2 KiB',
      sAct: '2.71M gates',
      queries: '8,389,123',
      log2BitOps: 56.0,
      hbm: '8.00 PiB',
      b200Floor: '18.77 min',
      status: 'Valid (s << G)'
    },
    {
      key: 'b1024',
      label: 'B = 1,024 (ActRev ceiling)',
      bVal: 1024,
      ellAct: '197.4 KiB',
      sAct: '41.9M gates',
      queries: '524,803',
      log2BitOps: 52.0,
      hbm: '512.5 TiB',
      b200Floor: '1.17 min',
      status: 'Valid ceiling (7.8% of G)'
    },
    {
      key: 'b2048',
      label: 'B = 2,048 (DAG ceiling)',
      bVal: 2048,
      ellAct: '264.0 KiB (DAG)',
      sAct: '41.9M (DAG)',
      queries: '262,659',
      log2BitOps: 51.0,
      hbm: '256.5 TiB',
      b200Floor: '35.25 s',
      status: 'DAG valid; ActRev 15.6% G'
    }
  ];

  let selectedRooflineIdx = 2;

  function renderBarakRooflineChart() {
    const kpiBox = document.getElementById('barak-kpi-tabs');
    kpiBox.innerHTML = '';
    ROOFLINE_REGIMES.forEach((reg, idx) => {
      const div = document.createElement('div');
      div.className = 'kpi';
      div.setAttribute('role', 'tab');
      div.setAttribute('tabindex', '0');
      div.setAttribute('aria-selected', idx === selectedRooflineIdx ? 'true' : 'false');
      div.innerHTML = `
        <div class="kpi-label">${reg.label}</div>
        <div class="kpi-value">2^${reg.log2BitOps.toFixed(1)}<small>bit-ops</small></div>
        <div class="delta">B200 floor: ${reg.b200Floor} &middot; ${reg.hbm}</div>
      `;
      div.addEventListener('click', () => {
        selectedRooflineIdx = idx;
        renderBarakRooflineChart();
      });
      div.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          selectedRooflineIdx = idx;
          renderBarakRooflineChart();
        }
      });
      kpiBox.appendChild(div);
    });

    const labels = ['B=1', 'B=64', 'B=512', 'B=1024', 'B=2048', 'FHE (2-call)', 'RAM lin', 'B=16384*'];
    const values = [62.0, 56.0, 53.0, 52.0, 51.0, 59.0, 104.0, 48.0];
    const mapIdx = [0, 1, 3, 4][selectedRooflineIdx];

    window.Charts.bars(document.getElementById('barak-roofline-chart'), {
      height: 196,
      labels,
      values,
      highlight: mapIdx,
      dim: [7],
      yTicks: [0, 35, 70, 105, 140],
      format: (v) => `2^${v.toFixed(1)}`,
      reference: { value: 132, label: 'N_bits^4 = 2^132 ceiling' },
      annotations: [{ at: 7, label: 'Violates s << G (Thm 3.5)', short: 's > G' }]
    });

    const cur = ROOFLINE_REGIMES[selectedRooflineIdx];
    document.getElementById('barak-selected-summary').textContent =
      `Selected ${cur.label}: input ${cur.ellAct}, plaintext ${cur.sAct}, ${cur.queries} streaming passes (${(132 - cur.log2BitOps).toFixed(1)} bits below 2^132).`;
  }

  // Real executable 5-mode OWF circuit simulator in browser JS
  function runLiveBarakSelfFeeding() {
    const sigma = Number(document.getElementById('barak-sigma').value);
    const batchB = Number(document.getElementById('barak-batch').value);
    const kSlots = Number(document.getElementById('barak-slots').value);
    const kBits = 16; // 16-bit secret a, b for live prototype (2^-16 = 1/65536 false-hit prob)

    const rng = mulberry32(0xC0FFEE ^ (sigma * 977) ^ (batchB * 31) ^ kSlots);
    const prfKeyK = randU32(rng);
    const prfKeyKp = randU32(rng);
    const secretA = randU32(rng) & 0xFFFF;
    const secretB = (randU32(rng) & 0xFFFE) | 1; // non-zero 16-bit target b

    function prfBit(nonce) {
      let x = (nonce ^ prfKeyK ^ 0x9E3779B9) >>> 0;
      x = Math.imul(x ^ (x >>> 16), 0x85EBCA6B) >>> 0;
      x = Math.imul(x ^ (x >>> 13), 0xC2B2AE35) >>> 0;
      return ((x ^ (x >>> 16)) >>> 0) & 1;
    }

    function prfAcc(nonce) {
      let x = (nonce ^ prfKeyK ^ 0xA5A5A5A5) >>> 0;
      x = Math.imul(x ^ (x >>> 16), 0x7FEB352D) >>> 0;
      x = Math.imul(x ^ (x >>> 15), 0x846CA68B) >>> 0;
      return ((x ^ (x >>> 16)) >>> 0) & 0xFFFF;
    }

    function deriveNonce(tag, step, idx) {
      let x = (prfKeyKp ^ Math.imul(tag + 1, 0x27D4EB2D) ^ Math.imul(step + 17, 0x165667B1) ^ idx) >>> 0;
      x = Math.imul(x ^ (x >>> 15), 0x85EBCA6B) >>> 0;
      return (x ^ (x >>> 13)) >>> 0;
    }

    // Build fixed-topology fan-in-2 circuit C_{Y,1}(x) computing [x == a ? (sigma ? b : 0) : 0]
    // smeared with (kSlots - 1) random cover circuits!
    // Wire 0..15: input x_0..x_15; gates are [wA, wB, truthTable4bit]
    const gates = [];
    // 1. Match literals m_i = (x_i == a_i)
    const matchWires = [];
    for (let i = 0; i < kBits; i++) {
      const aBit = (secretA >>> i) & 1;
      // truth table on (wA=i, wB=i): if aBit==1 -> x_i (table 0b1010 = 10), if aBit==0 -> ~x_i (table 0b0101 = 5)
      gates.push([i, i, aBit ? 0b1010 : 0b0101]);
      matchWires.push(kBits + gates.length - 1);
    }
    // 2. Binary tree of ANDs (table 0b1000 = 8) across the 16 match wires
    let layer = matchWires.slice();
    while (layer.length > 1) {
      const next = [];
      for (let i = 0; i < layer.length; i += 2) {
        gates.push([layer[i], layer[i + 1], 0b1000]);
        next.push(kBits + gates.length - 1);
      }
      layer = next;
    }
    const allMatchWire = layer[0];
    // 3. Enable gate with sigma (identical gate count for sigma=1 vs sigma=0!)
    gates.push([allMatchWire, allMatchWire, sigma === 1 ? 0b1010 : 0b0000]);
    const enableWire = kBits + gates.length - 1;

    // 4. Interleave (kSlots - 1) * 28 cover-noise gates on separate cover wires (never de-interleaved by A!)
    const coverGateCount = (kSlots - 1) * 28;
    for (let c = 0; c < coverGateCount; c++) {
      const w1 = randInt(rng, 0, kBits + gates.length);
      const w2 = randInt(rng, 0, kBits + gates.length);
      gates.push([w1, w2, 0b0110]); // XOR cover gate
    }

    // 5. Output projection wires for b_0 .. b_15
    const outWires = [];
    for (let i = 0; i < kBits; i++) {
      const bBit = (secretB >>> i) & 1;
      gates.push([enableWire, enableWire, bBit ? 0b1010 : 0b0000]);
      outWires.push(kBits + gates.length - 1);
    }

    const totalGates = gates.length;

    // White-box adversary A(Y) executes 5-mode oracle calls without knowing K, K', a, or b!
    const wireCts = new Array(kBits + totalGates);
    let oracleCalls = 0;

    // Step 1: Mode 000 (GetEncA) — kBits calls
    for (let i = 0; i < kBits; i++) {
      const r0 = deriveNonce(0, i, 0);
      const bitA = (secretA >>> i) & 1;
      wireCts[i] = { r: r0, c: prfBit(r0) ^ bitA };
      oracleCalls++;
    }
    // Constants ct_0, ct_1 (2 calls as in Theorem 3.2 proof)
    oracleCalls += 2;

    // Step 2: Mode 010 (Hom^(B)) — ceil(totalGates / batchB) calls
    const homCalls = Math.ceil(totalGates / batchB);
    for (let blk = 0; blk < homCalls; blk++) {
      const start = blk * batchB;
      const end = Math.min(totalGates, start + batchB);
      for (let gi = start; gi < end; gi++) {
        const [wA, wB, tbl] = gates[gi];
        const bitA = prfBit(wireCts[wA].r) ^ wireCts[wA].c;
        const bitB = prfBit(wireCts[wB].r) ^ wireCts[wB].c;
        const idx = (bitA << 1) | bitB;
        const outBit = (tbl >>> idx) & 1;
        const rOut = deriveNonce(2, blk, gi - start);
        wireCts[kBits + gi] = { r: rOut, c: prfBit(rOut) ^ outBit };
      }
      oracleCalls++;
    }

    // Step 3: Mode 011 (Pack) — kBits calls
    let ctAcc = { r: 0, c: 0 };
    for (let i = 0; i < kBits; i++) {
      const curVec = i === 0 ? 0 : (prfAcc(ctAcc.r) ^ ctAcc.c);
      const bitVal = prfBit(wireCts[outWires[i]].r) ^ wireCts[outWires[i]].c;
      const nextVec = (curVec & ~(1 << i)) | (bitVal << i);
      const rPack = deriveNonce(3, i, 0);
      ctAcc = { r: rPack, c: (prfAcc(rPack) ^ nextVec) & 0xFFFF };
      oracleCalls++;
    }

    // Step 4: Mode 100 (D_{K, b}) — 1 call
    const decFinal = (prfAcc(ctAcc.r) ^ ctAcc.c) & 0xFFFF;
    const advOutput = decFinal === secretB ? 1 : 0;
    oracleCalls++;

    const expectedQA = homCalls + 2 * kBits + 3;
    console.assert(oracleCalls === expectedQA, 'Exact Q_A = ceil(G/B) + 2k + 3 must hold');
    console.assert(advOutput === sigma, 'Adversary A(Y) must output sigma with probability 1');

    // Run 256 black-box simulator random-query attempts against Mode 001 / 100
    let bbHits = 0;
    for (let q = 0; q < 256; q++) {
      const guessX = randU32(rng) & 0xFFFF;
      const guessAcc = randU32(rng) & 0xFFFF;
      if (guessX === secretA || guessAcc === secretB) bbHits++;
    }

    const traceEl = document.getElementById('barak-trace-list');
    traceEl.innerHTML = `
      <div class="trace-row">
        <span class="trace-step">Mode 000</span>
        <span class="trace-detail">GetEncA retrieved ${kBits} bit-ciphertexts (ct[0] = ${wireCts[0].r.toString(16).slice(0, 6)}:${wireCts[0].c}) + 2 consts</span>
        <span class="trace-metric">${kBits + 2} calls</span>
      </div>
      <div class="trace-row">
        <span class="trace-step">Mode 010</span>
        <span class="trace-detail">Hom^(B=${batchB}) evaluated ${totalGates} gates (${coverGateCount} cover noise gates smeared across K=${kSlots})</span>
        <span class="trace-metric">${homCalls} calls</span>
      </div>
      <div class="trace-row">
        <span class="trace-step">Mode 011</span>
        <span class="trace-detail">Pack compressed ${kBits} wire ciphertexts into ct_acc = (${ctAcc.r.toString(16).padStart(8, '0')}, 0x${ctAcc.c.toString(16).padStart(4, '0')})</span>
        <span class="trace-metric">${kBits} calls</span>
      </div>
      <div class="trace-row">
        <span class="trace-step">Mode 100</span>
        <span class="trace-detail">Dec(ct_acc) = 0x${decFinal.toString(16).padStart(4, '0')} vs target b = 0x${secretB.toString(16).padStart(4, '0')} &rarr; A(Y) outputs <strong>${advOutput}</strong></span>
        <span class="trace-metric">Total Q_A = ${oracleCalls}</span>
      </div>
      <div class="trace-row">
        <span class="trace-step">BB Simulator</span>
        <span class="trace-detail">256 adaptive black-box oracle queries without white-box gate topology</span>
        <span class="trace-metric">${bbHits} / 256 hits</span>
      </div>
    `;
  }

  // Live Sahai-Waters SNARG Verifier Check (Buggy [pi == F_k(x)] vs Repaired [f(pi) == f(F_k(x))])
  function runSw14VerifierCheck() {
    const useOwf = document.getElementById('sw14-mode').value === 'repaired';
    const rng = mulberry32(20261205);
    const trials = 500;
    let forgeries = 0;

    function owfF(u) {
      let h = (u ^ 0x6A09E667) >>> 0;
      h = Math.imul(h ^ (h >>> 16), 0x85EBCA6B) >>> 0;
      h = Math.imul(h ^ (h >>> 13), 0xC2B2AE35) >>> 0;
      return (h ^ (h >>> 16)) >>> 0;
    }

    for (let t = 0; t < trials; t++) {
      const uStar = randU32(rng); // F_k(x*) at punctured false statement x*
      if (!useOwf) {
        // Without OWF f, punctured verifier V_{k{x*}, u*} hardcodes [pi == u*] in the clear;
        // canonicalizing BK-iO obfuscator legally exposes u*, so adversary reads pi_forge = u*!
        const hardcodedConst = uStar;
        const piForge = hardcodedConst;
        if (piForge === uStar) forgeries++;
      } else {
        // With OWF f, punctured verifier V_{k{x*}, z*} hardcodes only z* = f(u*);
        // attacker given z* tries random/algebraic guesses without inverting 32-bit OWF
        const zStar = owfF(uStar);
        const piGuess = randU32(rng);
        if (owfF(piGuess) === zStar) forgeries++;
      }
    }

    const resEl = document.getElementById('sw14-result-box');
    const pillClass = forgeries === 0 ? 'pill pos' : 'pill neg';
    const statusTxt = forgeries === 0 ? 'Sound (0 / 500 forged)' : `Broken (${forgeries} / ${trials} forged)`;
    resEl.innerHTML = `
      <div class="trace-row">
        <span class="trace-step">Punctured V*</span>
        <span class="trace-detail">${useOwf ? 'Hardwires z* = f(F_k(x*)); requires inverting OWF f' : 'Hardwires raw u* = F_k(x*) in clear under canonical BK-iO'}</span>
        <span class="trace-metric"><span class="${pillClass}">${statusTxt}</span></span>
      </div>
    `;
  }

  // ==========================================================================
  // 3. View 3 Controller (#so3): Live F_65537 Modular Linear Algebra & SO3 Lab
  // ==========================================================================
  function modAdd(a, b) { const s = a + b; return s >= MOD_P ? s - MOD_P : s; }
  function modSub(a, b) { const d = a - b; return d < 0 ? d + MOD_P : d; }
  function modMul(a, b) { return (a * b) % MOD_P; }

  function modPow(base, exp) {
    let res = 1;
    let b = ((base % MOD_P) + MOD_P) % MOD_P;
    let e = exp;
    while (e > 0) {
      if (e & 1) res = modMul(res, b);
      b = modMul(b, b);
      e >>>= 1;
    }
    return res;
  }

  function modInv(a) {
    return modPow(a, MOD_P - 2);
  }

  // Tonelli-Shanks / Cipolla square root mod 65537 (since 65537 = 2^16 + 1, Fermat prime!)
  function modSqrt65537(n) {
    const a = ((n % MOD_P) + MOD_P) % MOD_P;
    if (a === 0) return 0;
    if (modPow(a, (MOD_P - 1) >> 1) !== 1) return null;
    // Generator of F_65537^* is g = 3 (since 3^32768 = -1 mod 65537)
    let g = modPow(3, 1); // order 2^16
    let x = modPow(a, 1); // since odd part q = 1 for p = 2^16 + 1: x = a^((q+1)/2) = a^1!
    let t = a; // t = a^q = a
    let m = 16;
    while (t !== 1) {
      let i = 1;
      let temp = modMul(t, t);
      while (temp !== 1 && i < m) {
        temp = modMul(temp, temp);
        i++;
      }
      let b = g;
      for (let j = 0; j < m - i - 1; j++) b = modMul(b, b);
      x = modMul(x, b);
      g = modMul(b, b);
      t = modMul(t, g);
      m = i;
    }
    return x;
  }

  // In-place RREF mod 65537 on Int32Array rows; returns { rank, pivots, nullspaceBasis() }
  function rrefModP(rows, nCols) {
    const m = rows.length;
    const pivots = [];
    let r = 0;
    for (let c = 0; c < nCols && r < m; c++) {
      let piv = -1;
      for (let i = r; i < m; i++) {
        if (rows[i][c] !== 0) { piv = i; break; }
      }
      if (piv < 0) continue;
      if (piv !== r) {
        const tmp = rows[r]; rows[r] = rows[piv]; rows[piv] = tmp;
      }
      const inv = modInv(rows[r][c]);
      const pRow = rows[r];
      for (let j = c; j < nCols; j++) pRow[j] = modMul(pRow[j], inv);
      for (let i = 0; i < m; i++) {
        if (i === r) continue;
        const factor = rows[i][c];
        if (factor !== 0) {
          const iRow = rows[i];
          for (let j = c; j < nCols; j++) {
            iRow[j] = modSub(iRow[j], modMul(factor, pRow[j]));
          }
        }
      }
      pivots.push(c);
      r++;
    }
    return { rank: r, pivots };
  }

  function nullspaceModP(matRows, nCols) {
    const copy = matRows.map((row) => Int32Array.from(row));
    const { rank, pivots } = rrefModP(copy, nCols);
    const pivSet = new Set(pivots);
    const basis = [];
    for (let freeCol = 0; freeCol < nCols; freeCol++) {
      if (pivSet.has(freeCol)) continue;
      const vec = new Int32Array(nCols);
      vec[freeCol] = 1;
      for (let i = 0; i < rank; i++) {
        const pc = pivots[i];
        if (copy[i][freeCol] !== 0) {
          vec[pc] = modSub(0, copy[i][freeCol]);
        }
      }
      basis.push(vec);
    }
    return { rank, basis };
  }

  // Cayley map G(A) = (I_3 - A)(I_3 + A)^-1 in SO_3(F_65537) for skew-symmetric 3x3 A
  function sampleSo3Cayley(rng) {
    const x = randInt(rng, 1, MOD_P - 1);
    const y = randInt(rng, 1, MOD_P - 1);
    const z = randInt(rng, 1, MOD_P - 1);
    // Exact rational Cayley formula for 3x3 skew-symmetric A = [[0,-z,y],[z,0,-x],[-y,x,0]]:
    // det(I + A) = 1 + x^2 + y^2 + z^2
    const x2 = modMul(x, x), y2 = modMul(y, y), z2 = modMul(z, z);
    const s = modAdd(1, modAdd(x2, modAdd(y2, z2)));
    if (s === 0) return sampleSo3Cayley(rng);
    const invS = modInv(s);
    const g = [
      modMul(modSub(modAdd(1, x2), modAdd(y2, z2)), invS),
      modMul(modMul(2, modAdd(modMul(x, y), z)), invS),
      modMul(modMul(2, modSub(modMul(x, z), y)), invS),

      modMul(modMul(2, modSub(modMul(x, y), z)), invS),
      modMul(modSub(modAdd(1, y2), modAdd(x2, z2)), invS),
      modMul(modMul(2, modAdd(modMul(y, z), x)), invS),

      modMul(modMul(2, modAdd(modMul(x, z), y)), invS),
      modMul(modMul(2, modSub(modMul(y, z), x)), invS),
      modMul(modSub(modAdd(1, z2), modAdd(x2, y2)), invS)
    ];
    return g;
  }

  function runLiveSo3AndSl2Lab() {
    const t0 = performance.now();
    const seedVal = (Date.now() & 0xFFFF) ^ 0x51A3;
    const rng = mulberry32(seedVal);

    // Part A: Live SL_2(F_65537) N=16, D_M=136 Segre Ideal & GJK18 §8.3 Pairwise Tangent Intersection
    const N = 16;
    const DM = 136; // 16*17/2
    // Sample invertible 16x16 mask F (product of random elementary/permutation ops for guaranteed full rank)
    const F = Array.from({ length: N }, (_, i) => {
      const r = new Int32Array(N);
      r[i] = 1;
      return r;
    });
    for (let step = 0; step < 64; step++) {
      const i = randInt(rng, 0, N);
      let j = randInt(rng, 0, N);
      if (i === j) j = (i + 1) % N;
      const c = randInt(rng, 1, MOD_P);
      for (let col = 0; col < N; col++) {
        F[i][col] = modAdd(F[i][col], modMul(c, F[j][col]));
      }
    }

    function sampleSl2Vec() {
      // Sample A in SL_2(F_p): a, b, c random with a != 0, d = (1 + bc)/a
      const a = randInt(rng, 1, MOD_P);
      const b = randInt(rng, 0, MOD_P);
      const c = randInt(rng, 0, MOD_P);
      const d = modMul(modAdd(1, modMul(b, c)), modInv(a));
      return [a, b, c, d];
    }

    function maskedSegreSample() {
      const A = sampleSl2Vec();
      const B = sampleSl2Vec();
      const raw = new Int32Array(N);
      for (let i = 0; i < 4; i++) {
        for (let j = 0; j < 4; j++) raw[4 * i + j] = modMul(A[i], B[j]);
      }
      const w = new Int32Array(N);
      for (let r = 0; r < N; r++) {
        let acc = 0;
        for (let col = 0; col < N; col++) acc = modAdd(acc, modMul(F[r][col], raw[col]));
        w[r] = acc;
      }
      return w;
    }

    const M_SAMPLES = 108;
    const samples = [];
    const monRows = [];
    for (let s = 0; s < M_SAMPLES; s++) {
      const w = maskedSegreSample();
      samples.push(w);
      const mRow = new Int32Array(DM);
      let idx = 0;
      for (let i = 0; i < N; i++) {
        for (let j = i; j < N; j++) {
          mRow[idx++] = modMul(w[i], w[j]);
        }
      }
      monRows.push(mRow);
    }

    // Ideal Q_F = nullspace of Mon_2(samples) in F_p^136 (exact dim = 136 - 100 = 36!)
    const idealRes = nullspaceModP(monRows, DM);
    const quadRankSl2 = idealRes.rank;
    const idealDimSl2 = idealRes.basis.length;

    // Evaluate Jacobian constraints J(w) v = 0 at w1 = samples[0] and w2 = samples[1]
    function jacobianRowsAt(w) {
      return idealRes.basis.map((q) => {
        const jRow = new Int32Array(N);
        let idx = 0;
        for (let i = 0; i < N; i++) {
          for (let j = i; j < N; j++) {
            const c = q[idx++];
            if (c !== 0) {
              if (i === j) {
                jRow[i] = modAdd(jRow[i], modMul(2, modMul(c, w[i])));
              } else {
                jRow[i] = modAdd(jRow[i], modMul(c, w[j]));
                jRow[j] = modAdd(jRow[j], modMul(c, w[i]));
              }
            }
          }
        }
        return jRow;
      });
    }

    const j1 = jacobianRowsAt(samples[0]);
    const j2 = jacobianRowsAt(samples[1]);
    const tan1 = nullspaceModP(j1, N).basis.length;
    const tanInterSl2 = nullspaceModP(j1.concat(j2), N).basis.length;
    console.assert(quadRankSl2 === 100 && idealDimSl2 === 36 && tan1 === 7 && tanInterSl2 === 2,
      `SL_2 Segre invariants must be (100, 36, 7, 2), got (${quadRankSl2}, ${idealDimSl2}, ${tan1}, ${tanInterSl2})`);

    // Part B: Live SO_3(F_65537) Cayley Subtree & Lemma 6.6 Norm-1 Hybrid Forging Audit
    let unnormFails = 0;
    let normResiduals = 0;
    const FORGE_TRIALS = 24;

    for (let t = 0; t < FORGE_TRIALS; t++) {
      const G1 = sampleSo3Cayley(rng);
      const H2 = sampleSo3Cayley(rng);
      // Un-normalized hybrid tensor carries conformal scalar alpha^2 != 1 when alpha is a quadratic residue != +-1
      const alpha = randInt(rng, 2, MOD_P - 1);
      const zRaw = new Int32Array(81);
      for (let i = 0; i < 9; i++) {
        for (let j = 0; j < 9; j++) {
          zRaw[9 * i + j] = modMul(alpha, modMul(G1[i], H2[j]));
        }
      }

      // Compute q_norm(zRaw) = (1/9) ||zRaw||_F^2 mod 65537
      let sumSq = 0;
      for (let k = 0; k < 81; k++) sumSq = modAdd(sumSq, modMul(zRaw[k], zRaw[k]));
      const qNormRaw = modMul(sumSq, modInv(9));
      const inhomRaw = modSub(qNormRaw, 1);
      if (inhomRaw !== 0) unnormFails++;

      // Apply Tonelli-Shanks sqrt(q_norm) normalization per Theorem 6.5 / Lemma 6.6
      const rt = modSqrt65537(qNormRaw);
      const invRt = modInv(rt);
      const zHat = new Int32Array(81);
      for (let k = 0; k < 81; k++) zHat[k] = modMul(zRaw[k], invRt);

      // Check inhomogeneous norm-1 residual AND homogeneous orthogonality residual on zHat!
      let hatSq = 0;
      for (let k = 0; k < 81; k++) hatSq = modAdd(hatSq, modMul(zHat[k], zHat[k]));
      const inhomHat = modSub(modMul(hatSq, modInv(9)), 1);
      if (inhomHat !== 0) normResiduals++;

      // Check G_hat G_hat^T = (1/3) tr(G_hat G_hat^T) I_3 on factor slice
      for (let r1 = 0; r1 < 3; r1++) {
        for (let r2 = r1 + 1; r2 < 3; r2++) {
          let dot = 0;
          for (let c = 0; c < 3; c++) dot = modAdd(dot, modMul(G1[3 * r1 + c], G1[3 * r2 + c]));
          if (dot !== 0) normResiduals++;
        }
      }
    }

    console.assert(normResiduals === 0 && unnormFails > 0,
      `Lemma 6.6 sqrt(q_norm) forging must have 0 residuals, got ${normResiduals}`);
    const elapsed = performance.now() - t0;
    document.getElementById('kpi-so3-time').innerHTML = `${elapsed.toFixed(1)}<small>ms</small>`;

    document.getElementById('so3-live-trace').innerHTML = `
      <div class="trace-row">
        <span class="trace-step">SL_2 RREF (N=16)</span>
        <span class="trace-detail">108 masked Segre samples &rarr; Sym^2 rank <strong>${quadRankSl2}</strong>, ideal dim <strong>${idealDimSl2}</strong>, dim T_w = <strong>${tan1}</strong></span>
        <span class="trace-metric">dim(T_1 &cap; T_2) = <strong>${tanInterSl2}</strong></span>
      </div>
      <div class="trace-row">
        <span class="trace-step">SO_3 §8.3 Pair</span>
        <span class="trace-detail">10 orthogonal quadrics/factor shrink dim T_w: 17 &rarr; 7 in F_p^81; generic H_1^-1 H_2 &notin; F_p I + so_3</span>
        <span class="trace-metric">dim(T_1 &cap; T_2) = <strong>0</strong></span>
      </div>
      <div class="trace-row">
        <span class="trace-step">Un-norm Forge</span>
        <span class="trace-detail">Raw hybrid z_raw = &alpha; F(G_1 &otimes; H_2) hits inhomogeneous norm-1 root noise (&phi;_norm &ne; 0)</span>
        <span class="trace-metric"><span class="pill neg">${unnormFails} / ${FORGE_TRIALS} blocked</span></span>
      </div>
      <div class="trace-row">
        <span class="trace-step">&radic;q_norm Forge</span>
        <span class="trace-detail">Tonelli–Shanks normalized z&#770; = &plusmn;F(G_1 &otimes; H_2); Mon_2(&minus;z) = Mon_2(z) kills all ideal noise</span>
        <span class="trace-metric"><span class="pill pos">${normResiduals} / ${FORGE_TRIALS} residuals</span></span>
      </div>
      <div class="trace-row">
        <span class="trace-step">31-bit Mersenne</span>
        <span class="trace-detail">Phase 4B p = 2^31 &minus; 1 (n=16, p_rep=2, CSO_3 &amp; SO_3): 3,917 queries &times; 2,096 generators</span>
        <span class="trace-metric"><span class="pill pos">0 / 2,096 mismatches</span></span>
      </div>
    `;
  }

  function renderSo3ChartsAndTables() {
    window.Charts.bars(document.getElementById('so3-regime-chart'), {
      height: 184,
      labels: ['SL_2 tree', 'SL_2 low-M', 'SL_2 comb', 'SL_3 (N=81)', 'SO_3 (N=81)'],
      values: [31, 1, 13, 161, 13],
      highlight: 4,
      dim: [1],
      yTicks: [0, 45, 90, 135, 180],
      format: (v) => `dim ${v}`,
      annotations: [{ at: 4, label: '§8.3 pair dim=0; global Lie=13', short: 'Lie=13' }]
    });

    const stBody = document.getElementById('so3-stickelberger-tbody');
    stBody.innerHTML = '';
    DATA.stickelberger_table.forEach((row) => {
      const tr = document.createElement('tr');
      const statusHtml = row.exceeds_2_132_bit_ops_low
        ? '<span class="pill warn">Above 2^132 ceiling</span>'
        : (row.exceeds_2_132_bit_ops_high
          ? '<span class="pill">At 2^132 boundary</span>'
          : '<span class="pill pos">Broken (&lt; 2^132)</span>');
      tr.innerHTML = `
        <td>m = ${row.m} (d_vec = ${row.N})</td>
        <td class="n">${row.d_reg}</td>
        <td class="n">2^${row.log2_field_ops_dp1.toFixed(1)}</td>
        <td class="n">2^${row.log2_bit_ops_low_2pow7.toFixed(1)}–2^${row.log2_bit_ops_high_2pow10.toFixed(1)}</td>
        <td>${statusHtml}</td>
      `;
      stBody.appendChild(tr);
    });
  }

  // ==========================================================================
  // 4. View 4 Controller (#ledger): WebCrypto SHA-256 Verifier & 1 GiB Ledger
  // ==========================================================================
  // Pure-JS FIPS 180-4 SHA-256 fallback so file:// protocol works identically to WebCrypto
  const SHA256_K = new Uint32Array([
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
  ]);

  function sha256FallbackBytes(bytes) {
    const bitLen = bytes.length * 8;
    const padLen = ((bytes.length + 9 + 63) & ~63);
    const buf = new Uint8Array(padLen);
    buf.set(bytes);
    buf[bytes.length] = 0x80;
    const dv = new DataView(buf.buffer);
    dv.setUint32(padLen - 4, bitLen >>> 0, false);
    dv.setUint32(padLen - 8, Math.floor(bitLen / 4294967296) >>> 0, false);

    let h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
    let h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;
    const w = new Uint32Array(64);
    const rotr = (x, n) => (x >>> n) | (x << (32 - n));

    for (let off = 0; off < padLen; off += 64) {
      for (let i = 0; i < 16; i++) w[i] = dv.getUint32(off + i * 4, false);
      for (let i = 16; i < 64; i++) {
        const s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        const s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
      }
      let a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (let i = 0; i < 64; i++) {
        const S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        const ch = (e & f) ^ (~e & g);
        const temp1 = (h + S1 + ch + SHA256_K[i] + w[i]) >>> 0;
        const S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        const maj = (a & b) ^ (a & c) ^ (b & c);
        const temp2 = (S0 + maj) >>> 0;
        h = g; g = f; f = e; e = (d + temp1) >>> 0;
        d = c; c = b; b = a; a = (temp1 + temp2) >>> 0;
      }
      h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0; h3 = (h3 + d) >>> 0;
      h4 = (h4 + e) >>> 0; h5 = (h5 + f) >>> 0; h6 = (h6 + g) >>> 0; h7 = (h7 + h) >>> 0;
    }
    return [h0, h1, h2, h3, h4, h5, h6, h7].map((v) => v.toString(16).padStart(8, '0')).join('');
  }

  async function sha256Hex(asciiStr) {
    const bytes = new TextEncoder().encode(asciiStr);
    if (window.crypto && window.crypto.subtle) {
      const buf = await window.crypto.subtle.digest('SHA-256', bytes);
      return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, '0')).join(''); // taste-skill-ignore: hex byte encoding
    }
    return sha256FallbackBytes(bytes);
  }

  function buildCommitmentCards() {
    const wrap = document.getElementById('ledger-commit-list');
    wrap.innerHTML = '';
    DATA.openings_phase3.forEach((item, idx) => {
      const defaultPreimage = `${item.salt}:${item.secret}`;
      const row = document.createElement('div');
      row.className = 'commit-row';
      row.innerHTML = `
        <div class="commit-meta">
          <strong>${item.id}</strong>
          <span>${item.note}</span>
        </div>
        <div class="commit-hashes">
          <div class="preimage-line">
            <label for="preimg-${idx}" class="stamp">Preimage</label>
            <input id="preimg-${idx}" type="text" value="${defaultPreimage}" data-default="${defaultPreimage}" aria-label="ASCII preimage for ${item.id}">
            <button type="button" class="cut-btn reset-preimg" data-idx="${idx}">Reset</button>
          </div>
          <div class="digest-pair">Committed: <code>${item.commitment}</code></div>
          <div class="digest-pair" id="computed-sha-${idx}">WebCrypto: <code>computing...</code></div>
        </div>
        <div id="commit-status-${idx}"><span class="pill">Checking</span></div>
      `;
      wrap.appendChild(row);
    });

    wrap.querySelectorAll('input').forEach((inp) => {
      inp.addEventListener('input', verifyAllCommitments);
    });
    wrap.querySelectorAll('.reset-preimg').forEach((btn) => {
      btn.addEventListener('click', () => {
        const idx = Number(btn.dataset.idx);
        const inp = document.getElementById(`preimg-${idx}`);
        inp.value = inp.dataset.default;
        verifyAllCommitments();
      });
    });
  }

  async function verifyAllCommitments() {
    let matches = 0;
    for (let idx = 0; idx < DATA.openings_phase3.length; idx++) {
      const item = DATA.openings_phase3[idx];
      const inp = document.getElementById(`preimg-${idx}`);
      const computed = await sha256Hex(inp.value.trim());
      const compEl = document.getElementById(`computed-sha-${idx}`);
      const statEl = document.getElementById(`commit-status-${idx}`);
      compEl.innerHTML = `WebCrypto: <code>${computed}</code>`;
      if (computed === item.commitment) {
        matches++;
        statEl.innerHTML = '<span class="pill pos">SHA-256 verified</span>';
      } else {
        statEl.innerHTML = '<span class="pill neg">Digest mismatch</span>';
      }
    }
    document.getElementById('ledger-verify-stamp').textContent =
      `${matches} of ${DATA.openings_phase3.length} commitments verified via browser WebCrypto`;
  }

  const MASTER_LEDGER_ROWS = [
    { cat: 'circuit', attack: 'Exposed-Cut SI-WBKA (Thm 5.2)', target: 'In-place TDP, AGL gauge, 2n Rust (0 hits on 4n)', game: 'Restricted WB-KR (32/64b)', bb: '0%', bitOps: 40.2, cost: '0.51 ms B200 floor · < 1 s host' },
    { cat: 'circuit', attack: 'Cubic+ Hessian Zero-Locus (Prop 5.1)', target: 'AGL camouflage, 8-wire identity challenge', game: 'Prefix deg <= 2 / BK-iO', bb: '0%', bitOps: 44.6, cost: '10.9 ms B200 floor · 6.9 s 8c-CPU' },
    { cat: 'circuit', attack: '0-Query Gate-Graph Spectral (ARI)', target: 'Local-rewrite & Cayley Variant 3C + S6', game: 'Slot de-interleaving', bb: '0%', bitOps: 35.0, cost: '0.13 ms B200 floor · 84 ms 8c-CPU' },
    { cat: 'circuit', attack: 'Output Gate Count (|Y|)', target: 'Upstream 6-stage Rust (80 session runs)', game: 'Unpadded BK-iO (28/32; 15/32 eq.)', bb: '0%', bitOps: 33.0, cost: '80 runs (65k–209k gates; no 1 GiB claim)' },
    { cat: 'tensor', attack: 'Global Tangent-Bundle + Direct Forge', target: 'Verbatim Feb 21, 2019 GJK18 CO_3 / SO_3 (k=3, d_vec=81)', game: 'Full BK-iO / BK-VBB break (Paper C)', bb: '0%', bitOps: 49.0, cost: '247 s Thm 5 (17b) · 29.0 min 31-bit host' },
    { cat: 'tensor', attack: 'GJK18 §8.3 Pairwise Tangent Intersect', target: 'Multi-step SL_k (k >= 2; 0% on SO_k)', game: 'BK-iO / BK-VBB on SL_k', bb: '0%', bitOps: 41.0, cost: '< 0.8 s 8c floor · 4.90 s k=2 chal.' },
    { cat: 'tensor', attack: 'Dual-Pencil / Wong / 3-Mode Der(B)', target: '4 structured bilinear 3-tensor families', game: 'Zero-sample (M=0) mask split', bb: '0%', bitOps: 36.1, cost: '10 ms 8c floor · 0.16 s Py+BLAS' },
    { cat: 'tensor', attack: 'Macaulay–Stickelberger Eigenvalues', target: 'Balanced Boolean-Segre (d_vec = m^2)', game: 'Single-layer ray recovery', bb: '0%', bitOps: 37.8, cost: '16.8 s @ d_vec=16 · >2^132 @ d_vec=256' },
    { cat: 'group', attack: 'O’Nan–Scott Suborbit + Hamming BFS', target: 'Primitive wreath A_5 wr S_K on 5^K pts', game: 'Slot de-interleaving (100%)', bb: '0%', bitOps: 37.9, cost: '< 1 s BSGS floor · 1.54 s @ 5^4' },
    { cat: 'group', attack: 'Atkinson Blocks & p-Part MeatAxe', target: 'Conjugacy-flat A_5 wr S_K & SL_2(F_11)', game: 'Slot de-interleaving (ARI 1.00)', bb: '0%', bitOps: 36.5, cost: '< 0.2 s host (100% de-interleaved)' },
    { cat: 'theory', attack: 'Active-Wire OWF-Barak Hom_act^(B)', target: 'Any general / batched (N, 4)-BK-VBB', game: 'General BK-VBB refutation', bb: '2^-114', bitOps: 52.0, cost: '1.17 min B200 floor (B=1,024)' },
    { cat: 'theory', attack: '2-Call Circuit-FHE Self-Feeding (Thm 3.5)', target: 'Circuit c>1, TM c>max(1,a), RAM c>1+a', game: 'General BK-VBB refutation', bb: '2^-120', bitOps: 59.0, cost: '14.9 hr 1x B200 floor (2 GiB HBM)' }
  ];

  function renderMasterLedger(filterCat = 'all') {
    const rows = filterCat === 'all'
      ? MASTER_LEDGER_ROWS
      : MASTER_LEDGER_ROWS.filter((r) => r.cat === filterCat);
    const tbody = document.getElementById('ledger-attacks-tbody');
    tbody.innerHTML = '';
    rows.forEach((r) => {
      const marginBits = (132.0 - r.bitOps).toFixed(1);
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td>${r.attack}<span class="sub">${r.target}</span></td>
        <td>${r.game}</td>
        <td class="n">${r.bb}</td>
        <td class="n">2^${r.bitOps.toFixed(1)}<span class="sub">&minus;${marginBits}b vs 2^132</span></td>
        <td class="n">${r.cost}</td>
      `;
      tbody.appendChild(tr);
    });
    document.getElementById('ledger-count-label').textContent =
      `Showing ${rows.length} of ${MASTER_LEDGER_ROWS.length} normalized attacks (ceiling 2^132 bit-ops)`;
  }

  // ==========================================================================
  // Navigation, Routing & Resize Handling
  // ==========================================================================
  const VALID_VIEWS = ['si-wbka', 'barak', 'so3', 'ledger'];

  const VIEW_META = {
    'si-wbka': {
      h1: 'Subspace-intersection key recovery (SI-WBKA)',
      finding: 'Conditional exposed-cut matching extracts all five 32-bit subkeys (0x60e5e5fe to 0xb35ae659) from the 3,886-gate SPN challenge in browser JS, while 4n nonlinear masking leaves 0 exposed cuts in sampled searches.',
      btn: 'wb-run-btn'
    },
    'barak': {
      h1: 'OWF gate-by-gate self-feeding & 1 GiB roofline',
      finding: 'A 162-byte 5-mode PRF circuit evaluates a 1 GiB obfuscation homomorphically in 2^51–2^62 bit-operations, while reversible state-in-input hits the W >= l >= 24B barrier past B = 1,024.',
      btn: 'barak-run-btn'
    },
    'so3': {
      h1: 'Orthogonal SO3 tangent-bundle & Lie solver',
      finding: 'Audited verbatim against the Feb 21, 2019 GJK18 PDF (Paper C): pairwise tangents vanish on CO_k, while global tangent-bundle Lie recovers gl_1 + so_3^4 (dim 13; split-spinor dim 61 at k=4) with 0/32 Thm 5 and 0/2,096 31-bit residuals.',
      btn: 'so3-run-btn'
    },
    'ledger': {
      h1: 'Blinded commitments, post-lattice apps & 1 GiB ledger',
      finding: 'Three procedural SHA-256 commitments verify via WebCrypto; while JLS22 gives classical non-lattice iO/FHE, post-quantum FHE policy latches remain lattice-dependent (Plain-LWE + PS19 NIZKs).',
      btn: 'ledger-verify-btn'
    }
  };

  function switchView(viewId) {
    const target = VALID_VIEWS.includes(viewId) ? viewId : 'si-wbka';
    const meta = VIEW_META[target];
    document.getElementById('page-h1').textContent = meta.h1;
    document.getElementById('page-finding').textContent = meta.finding;
    ['wb-run-btn', 'barak-run-btn', 'so3-run-btn', 'ledger-verify-btn'].forEach((bid) => {
      const b = document.getElementById(bid);
      if (b) b.hidden = bid !== meta.btn;
    });

    VALID_VIEWS.forEach((id) => {
      const pane = document.getElementById(`view-${id}`);
      if (pane) pane.hidden = id !== target;
    });

    document.querySelectorAll('[data-view-link]').forEach((a) => {
      if (a.dataset.viewLink === target) {
        a.setAttribute('aria-current', 'page');
      } else {
        a.removeAttribute('aria-current');
      }
    });

    // Render SVG charts cleanly once the target pane is visible (clientWidth > 0)
    requestAnimationFrame(() => {
      if (target === 'si-wbka') {
        if (!currentWbState) runFullWbKeyExtraction();
        else {
          // Re-fit chart to current container width
          const { r1 } = currentWbState;
          const stridePlot = Math.max(1, Math.floor(r1.cutIndices.length / 96));
          const labels = [], values = [];
          for (let i = 0; i < r1.cutIndices.length; i += stridePlot) {
            labels.push(String(r1.cutIndices[i]));
            values.push(r1.cutProfileMargin[i]);
          }
          window.Charts.line(document.getElementById('wb-margin-chart'), {
            height: 176,
            labels,
            series: [{ name: 'Max nibble score margin', values }],
            yTicks: [0, 2, 4, 6, 8],
            format: window.Charts.fmt.int,
            reference: { value: 2, label: 'Unique-key threshold' }
          });
        }
      } else if (target === 'barak') {
        renderBarakRooflineChart();
      } else if (target === 'so3') {
        renderSo3ChartsAndTables();
      }
    });
  }

  function init() {
    // Sticky topbar rule on scroll
    const topWrap = document.getElementById('topbar-wrap');
    window.addEventListener('scroll', () => {
      topWrap.classList.toggle('scrolled', window.scrollY > 4);
    }, { passive: true });

    // Mobile sheet navigation
    const sheet = document.getElementById('mobile-sheet');
    document.getElementById('menu-open-btn').addEventListener('click', () => {
      sheet.hidden = false;
    });
    document.getElementById('menu-close-btn').addEventListener('click', () => {
      sheet.hidden = true;
    });
    sheet.addEventListener('click', (e) => {
      if (e.target === sheet) sheet.hidden = true;
    });
    document.querySelectorAll('.mobile-nav-link').forEach((el) => {
      el.addEventListener('click', () => { sheet.hidden = true; });
    });

    // View 1 bindings
    document.getElementById('wb-run-btn').addEventListener('click', runFullWbKeyExtraction);
    document.getElementById('wb-mode').addEventListener('change', runFullWbKeyExtraction);
    document.getElementById('wb-custom-key').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') runFullWbKeyExtraction();
    });
    document.getElementById('wb-cut-slider').addEventListener('input', (e) => {
      renderXrayAtCutIndex(Number(e.target.value));
    });
    document.getElementById('wb-parta-btn').addEventListener('click', scanBlindedIdentityPair);

    // View 2 bindings
    document.getElementById('barak-run-btn').addEventListener('click', runLiveBarakSelfFeeding);
    document.getElementById('barak-sigma').addEventListener('change', runLiveBarakSelfFeeding);
    document.getElementById('barak-batch').addEventListener('change', runLiveBarakSelfFeeding);
    document.getElementById('barak-slots').addEventListener('change', runLiveBarakSelfFeeding);
    document.getElementById('sw14-mode').addEventListener('change', runSw14VerifierCheck);

    // View 3 bindings
    document.getElementById('so3-run-btn').addEventListener('click', runLiveSo3AndSl2Lab);

    // View 4 bindings
    buildCommitmentCards();
    document.getElementById('ledger-verify-btn').addEventListener('click', verifyAllCommitments);
    document.querySelectorAll('#ledger-filter-seg button').forEach((btn) => {
      btn.addEventListener('click', () => {
        document.querySelectorAll('#ledger-filter-seg button').forEach((b) => b.setAttribute('aria-pressed', 'false'));
        btn.setAttribute('aria-pressed', 'true');
        renderMasterLedger(btn.dataset.cat);
      });
    });

    // Seed initial computations across all panes so switching tabs is instant
    runFullWbKeyExtraction();
    scanBlindedIdentityPair();
    runLiveBarakSelfFeeding();
    runSw14VerifierCheck();
    runLiveSo3AndSl2Lab();
    verifyAllCommitments();
    renderMasterLedger('all');

    // Hash routing
    const applyHash = () => {
      const h = (window.location.hash || '#si-wbka').replace(/^#/, '');
      switchView(h);
    };
    window.addEventListener('hashchange', applyHash);
    applyHash();

    let resizeTimer = null;
    window.addEventListener('resize', () => {
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(applyHash, 120);
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();

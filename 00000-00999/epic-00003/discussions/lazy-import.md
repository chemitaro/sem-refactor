# Python move-file の遅延 import
要件は関数内の絶対 from import と dotted import を移動先に追従させ、別名と遅延評価を保つこと。設計は Rope の移動前に shadow 上で AST の対象範囲だけを編集し、移動後の残存検査を維持する。別名の有無とモジュール直下を回帰試験で確認し、案内更新、全試験、PR の順で進める。

// 집중 모드 (아직 틀만 있음)
using System;
using System.Drawing;

namespace Omogi
{
    sealed class FocusGuard
    {
        public static bool TestSelf;
        public Point? Spot { get; private set; }
        public bool FoundTab { get; private set; }
        public FocusGuard(Pet pet) { }
        public void Start() { }
        public void Stop() { }
    }
}

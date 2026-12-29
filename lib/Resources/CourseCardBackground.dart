enum CourseCardBackground {
  water('流动水面', 18, 0xFF7FCFDB),
  dawn('晨光玻璃', 26, 0xFFFFD09B),
  mist('雾中远山', 30, 0xFF90C9B9),
  rain('雨后窗景', 10, 0xFF99C0E2),
  aurora('极光薄纱', 30, 0xFFB2A4F5);

  const CourseCardBackground(this.label, this.seconds, this.tint);

  final String label;
  final int seconds;
  final int tint;
}

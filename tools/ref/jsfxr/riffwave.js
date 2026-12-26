// Stand-in for jsfxr's riffwave.js (RIFFWAVE.js by Pedro Ladaria, public domain), which sfxr.js loads for its WAV and
// data-URL output. make_expected.js uses only getRawBuffer(), so the real encoder isn't needed here. sfxr.js is unchanged.
function RIFFWAVE() {
  this.data = [];
  this.wav = [];
  this.dataURI = "";
  this.header = {};
  this.Make = function (data) { this.data = data; };
}
if (typeof module !== "undefined" && module.exports) module.exports = RIFFWAVE;

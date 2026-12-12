Pod::Spec.new do |s|
  s.name             = 'adkit_gdt'
  s.version          = '0.2.4'
  s.summary          = 'Tencent GDT rewarded video adapter for AdKit.'
  s.description      = <<-DESC
Tencent GDT (GDTMobSDK) rewarded video adapter for the AdKit mediation core.
                       DESC
  s.homepage         = 'https://github.com/matrix-ai-labs/adkit'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'Matrix AI Labs'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'adkit_gdt_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.dependency 'GDTMobSDK', '~> 4.16.12'
  s.platform         = :ios, '13.0'
  s.static_framework = true

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
  s.swift_version = '5.0'
end
